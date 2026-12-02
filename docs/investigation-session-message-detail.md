KB consulted: SwiftUI list selection and navigation across rebuilt rows.

# Opening a message from an iOS session

A session can group several updates in the same conversation card. Each update previously presented
its title and summary as text. A tap on the text had no destination. The summary was limited to three
displayed lines, while the inline disclosure used character and newline counts. Short prose could wrap
past three displayed lines on a narrow screen or at a large text size and have no disclosure.

Each title and summary now opens the detail for its own message ID. Short prose without an inline
disclosure wraps in full. Long or structured content retains the inline disclosure. Attachments,
reactions and decision controls stay outside the navigation links.

The regression cases in `SessionThreadsUITests` open the second update in a grouped card from its
summary and a title-only update from its title. The first case also opens and dismisses the attachment
viewer from the detail.
