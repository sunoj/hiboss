// Purpose: SSE client for real-time message streaming from hiboss server.
// Exports: SseEvent, OPENED and connect_sse, which reports whether the stream sent any bytes.
// Dependencies: reqwest, tokio::sync::mpsc, futures_util::StreamExt.

use futures_util::StreamExt;
use reqwest::Client;
use std::error::Error;
use tokio::sync::mpsc;

/// The first event of each stream. It is sent when the server has opened the stream, which carries
/// only messages created from then on; a reader that must not miss earlier ones lists them now.
pub const OPENED: &str = "opened";

pub struct SseEvent {
    pub event_type: String,
    pub data: String,
}

pub async fn connect_sse(
    client: &Client,
    url: &str,
    auth_token: &str,
    tx: mpsc::Sender<SseEvent>,
) -> Result<bool, Box<dyn Error>> {
    let response = client
        .get(url)
        .header("Authorization", format!("Bearer {}", auth_token))
        .header("Accept", "text/event-stream")
        .send()
        .await?;
    if !response.status().is_success() {
        return Err(format!("SSE connect failed: {}", response.status()).into());
    }
    let opened = SseEvent { event_type: OPENED.to_owned(), data: String::new() };
    if tx.send(opened).await.is_err() {
        return Ok(false);
    }
    let mut stream = response.bytes_stream();
    let mut decoder = Decoder::default();
    let mut received = false;
    while let Some(chunk) = stream.next().await {
        let chunk = chunk?;
        received |= !chunk.is_empty();
        for fragment in chunk.split_inclusive(|byte| *byte == b'\n') {
            if let Some(event) = decoder.push(fragment) {
                if tx.send(event).await.is_err() {
                    return Ok(received);
                }
            }
        }
    }
    Ok(received)
}

#[derive(Default)]
struct Decoder {
    partial: Vec<u8>,
    event_type: String,
    data: Option<String>,
}

impl Decoder {
    // Each fragment ends at the first LF or the chunk boundary. Decode only complete lines
    // so a UTF-8 code point split across packets survives without rescanning old bytes.
    fn push(&mut self, fragment: &[u8]) -> Option<SseEvent> {
        let Some(line) = fragment.strip_suffix(b"\n") else {
            self.partial.extend_from_slice(fragment);
            return None;
        };
        let line = if self.partial.is_empty() {
            line
        } else {
            self.partial.extend_from_slice(line);
            self.partial.as_slice()
        };
        let line = String::from_utf8_lossy(line.strip_suffix(b"\r").unwrap_or(line));
        let event = if line.is_empty() {
            let mut event_type = std::mem::take(&mut self.event_type);
            self.data.take().map(|data| {
                if event_type.is_empty() {
                    event_type.push_str("message");
                }
                SseEvent { event_type, data }
            })
        } else {
            let (field, value) = line.split_once(':').unwrap_or((&line, ""));
            let value = value.strip_prefix(' ').unwrap_or(value);
            match field {
                "event" => self.event_type = value.to_owned(),
                "data" => {
                    if let Some(data) = &mut self.data {
                        data.push('\n');
                        data.push_str(value);
                    } else {
                        self.data = Some(value.to_owned());
                    }
                }
                _ => {}
            }
            None
        };
        self.partial.clear();
        event
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    #[test]
    fn byte_fragments_preserve_utf8_and_reset_empty_events() {
        let mut decoder = Decoder::default();
        let input = "event: unused\n\n: ping\n\ndata: café 🐦\r\n\r\ndata: unfinished";
        let events: Vec<_> = input
            .as_bytes()
            .chunks(1)
            .filter_map(|b| decoder.push(b))
            .collect();
        assert_eq!(events.len(), 1);
        assert_eq!(events[0].event_type, "message");
        assert_eq!(events[0].data, "café 🐦");
    }

    #[test]
    fn complete_bursts_never_buffer_the_unread_tail() {
        let mut decoder = Decoder::default();
        let input = "data: live\n\n".repeat(4096);
        let frames = input.as_bytes().split_inclusive(|b| *b == b'\n');
        let count = frames.filter_map(|line| decoder.push(line)).count();
        assert_eq!(count, 4096);
        assert_eq!(decoder.partial.capacity(), 0);
    }

    #[tokio::test]
    async fn burst_delivers_crlf_and_multiline_frames_in_order() {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let url = format!("http://{}", listener.local_addr().unwrap());
        let server = tokio::spawn(async move {
            let (mut socket, _) = listener.accept().await.unwrap();
            let mut input = [0; 2048];
            socket.read(&mut input).await.unwrap();
            let body = "event: notice\r\ndata: first\r\ndata: second\r\n\r\ndata: last\n\n";
            let response = format!(
                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body}",
                body.len()
            );
            socket.write_all(response.as_bytes()).await.unwrap();
        });
        let (tx, mut rx) = mpsc::channel(4);
        assert!(connect_sse(&Client::new(), &url, "test", tx).await.unwrap());
        server.await.unwrap();
        assert_eq!(rx.recv().await.unwrap().event_type, OPENED);
        let first = rx.recv().await.unwrap();
        assert_eq!(first.event_type, "notice");
        assert_eq!(first.data, "first\nsecond");
        let second = rx.recv().await.unwrap();
        assert_eq!(second.event_type, "message");
        assert_eq!(second.data, "last");
        assert!(rx.recv().await.is_none());
    }
}
