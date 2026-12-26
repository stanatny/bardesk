**AI Quotas now shares one source list across displays.** Upgrade from v0.2.6 by enabling **Include Alpha releases** and checking for updates. If you use v0.2.5 or v0.2.6-alpha.2 or earlier, quit bardesk and replace it in Applications using the DMG once to switch signing identities.

- The first upgrade combines connected sources from your existing display profiles. Valid sign-ins and saved API keys carry over. Changing displays alone requires no new credentials.
- On a new display, open AI Quotas and choose **Save and enable**. Changes to sources, order, periods, rotation and refresh timing apply across displays. To hide the widget on just one screen, turn it off in that display’s layout.
- Each display keeps its own widget layout, amount visibility and canvas position. Dragging or resizing the unlocked dashboard saves the canvas as soon as you finish.

The quota helper is unchanged from v0.2.6. macOS may still request Keychain access, and expired sessions need a new sign-in.

Requires Apple Silicon and macOS 14 or later. This build is self-signed and has not been notarized by Apple.
