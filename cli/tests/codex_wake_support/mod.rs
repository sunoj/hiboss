// A stand-in for the Codex app-server daemon: a WebSocket JSON-RPC server on a Unix socket,
// reached through a fake `codex app-server proxy` on PATH that relays stdio to it.
// Records every turn/start; the thread status is set by the test. Dependencies: tungstenite.
#![allow(dead_code)]

use serde_json::{Value, json};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::UnixListener;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use tokio_tungstenite::tungstenite::{Message, accept};

const PROXY: &str = r#"#!/usr/bin/env python3
import os, socket, sys, threading
if sys.argv[1:] != ["app-server", "proxy"]:
    sys.exit(2)
s = socket.socket(socket.AF_UNIX)
s.connect(os.environ["HBW_CODEX_SOCK"])
def up():
    while True:
        data = os.read(0, 65536)
        if not data:
            break
        s.sendall(data)
    s.shutdown(socket.SHUT_WR)
threading.Thread(target=up, daemon=True).start()
while True:
    data = s.recv(65536)
    if not data:
        break
    os.write(1, data)
"#;

pub struct FakeCodex {
    pub socket: PathBuf,
    pub bin: PathBuf,
    status: Arc<Mutex<String>>,
    turns: Arc<Mutex<Vec<Value>>>,
}

impl FakeCodex {
    pub fn start(root: &std::path::Path, name: &str, status: &str) -> Self {
        let socket = PathBuf::from(format!("/tmp/hbw-{}-codex-{name}.sock", std::process::id()));
        let _ = std::fs::remove_file(&socket);
        let bin = root.join(format!("codex-bin-{name}"));
        std::fs::create_dir_all(&bin).unwrap();
        let codex = bin.join("codex");
        std::fs::write(&codex, PROXY).unwrap();
        std::fs::set_permissions(&codex, std::fs::Permissions::from_mode(0o755)).unwrap();
        let fake = Self { socket, bin, status: Arc::new(Mutex::new(status.into())), turns: Arc::default() };
        fake.serve(UnixListener::bind(&fake.socket).unwrap());
        fake
    }

    fn serve(&self, listener: UnixListener) {
        let (status, turns) = (self.status.clone(), self.turns.clone());
        std::thread::spawn(move || {
            for stream in listener.incoming().flatten() {
                let (status, turns) = (status.clone(), turns.clone());
                std::thread::spawn(move || {
                    let Ok(mut socket) = accept(stream) else { return };
                    while let Ok(Message::Text(text)) = socket.read() {
                        let request: Value = serde_json::from_str(&text).unwrap();
                        let Some(id) = request.get("id").cloned() else { continue };
                        let result = answer(&request, &status, &turns);
                        let reply = json!({"jsonrpc": "2.0", "id": id, "result": result});
                        if socket.send(Message::Text(reply.to_string().into())).is_err() {
                            return;
                        }
                    }
                });
            }
        });
    }

    /// Replaces the fake `codex` with one that never answers, as a hung proxy would.
    pub fn hang(&self) {
        std::fs::write(self.bin.join("codex"), "#!/bin/sh\nexec sleep 60\n").unwrap();
    }

    pub fn set_status(&self, status: &str) {
        *self.status.lock().unwrap() = status.into();
    }

    /// Every turn/start the daemon received, as its params.
    pub fn turns(&self) -> Vec<Value> {
        self.turns.lock().unwrap().clone()
    }

    /// PATH for hiboss runs: the fake `codex` first, then the system tools the fixture allows.
    pub fn path(&self) -> String {
        format!("{}:/usr/bin:/bin", self.bin.display())
    }
}

fn answer(request: &Value, status: &Mutex<String>, turns: &Mutex<Vec<Value>>) -> Value {
    match request["method"].as_str() {
        Some("thread/read") => {
            let kind = status.lock().unwrap().clone();
            json!({"thread": {"id": request["params"]["threadId"], "status": {"type": kind}}})
        }
        Some("turn/start") => {
            turns.lock().unwrap().push(request["params"].clone());
            json!({"turn": {"id": "turn-1", "status": "inProgress"}})
        }
        _ => json!({}),
    }
}

impl Drop for FakeCodex {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.socket);
    }
}
