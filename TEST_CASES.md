# Loza Quality Assurance Test Cases Catalog

Welcome to the **Loza** Quality Assurance Test Cases Catalog. This document outlines functional, regression, smoke, and edge-case testing procedures for the Loza iOS application (Transmission daemon remote management client).

---

## 1. Catalog Legend & Conventions

* **Identifiers:** `TC-<MODULE>-<NUMBER>`
  * `TC-SRV-*` — Server Management
  * `TC-LST-*` — Torrent List & Toolbar Filters
  * `TC-ACT-*` — Torrent Operations & Actions
  * `TC-DET-*` — Torrent Detail Screen
  * `TC-ADD-*` — Add Torrent Flows
  * `TC-PUR-*` — In-App Purchases (StoreKit 2 Tip Jar & Supporter)
  * `TC-LOC-*` — Localization & Tactile Haptics
  * `TC-PWR-*` — Lifecycle, Concurrency & Battery
  * `TC-SCR-*` — Automated Screenshots & App Store Connect Upload
* **Type / Priority:**
  * `Smoke`: Critical user paths and core functionality. Must pass before any release or major merge.
  * `Regression`: Edge cases, validation checks, network recovery, and secondary flows.

---

## 2. Server Management (`TC-SRV`)

### `[TC-SRV-001]` First Launch Empty State & Add First HTTP Server
- **Type / Priority:** `Smoke`
- **Preconditions:** Fresh application launch with no configured servers (or all existing servers deleted).
- **Steps:**
  1. Launch Loza.
  2. Observe empty state message indicating no server configured and tap "Configure Server" -> "Add First Server".
  3. Verify `ServerEditView` is pushed into the navigation stack (with leading `< Servers` back button and trailing blue checkmark button).
  4. Enter Name: `Home NAS`.
  5. Enter Host: valid local Transmission IP (e.g., `192.168.1.100`), Port: `9091`, Path: `/transmission/rpc`.
  6. Enter Username and Password if required by the daemon.
  7. Ensure "Use HTTPS" is toggled OFF.
  8. Tap "Test Connection".
  9. Upon success alert ("Connection Successful", version indicated), tap the blue checkmark button.
- **Expected Result:**
  - Connection test succeeds with green indicator/alert.
  - Server is saved into `UserDefaults` (metadata) and Keychain (credentials).
  - Pushed view dismisses back to `ServerListView` with the new server active, and tapping leading `xmark` returns to `TorrentListView` showing `Home NAS` in the navigation header.

---

### `[TC-SRV-002]` Add HTTPS Server with Self-Signed Certificate
- **Type / Priority:** `Regression`
- **Preconditions:** Transmission daemon running behind HTTPS reverse proxy with self-signed SSL certificate.
- **Steps:**
  1. Open Server Management from toolbar (`server.rack` menu -> "Manage Servers").
  2. Tap `+` (Add Server).
  3. Enter server Name, Host, Port (e.g. `443` or `9091`), and RPC path.
  4. Enable "Use HTTPS".
  5. Enable "Trust Self-Signed Certificates".
  6. Tap "Test Connection".
  7. Tap "Save".
- **Expected Result:**
  - Alamofire `DisabledTrustEvaluator` handles handshake without SSL pinning/validation error.
  - Test connection succeeds and torrent list loads successfully over HTTPS.

---

### `[TC-SRV-003]` Form Validation & Invalid Credentials (HTTP 401)
- **Type / Priority:** `Regression`
- **Preconditions:** Server list view or Add Server screen open.
- **Steps:**
  1. Attempt to tap "Save" or "Test Connection" with empty Host.
  2. Enter Host: `invalid host with spaces!!` or port `99999`.
  3. Enter valid Host but intentionally incorrect password.
  4. Tap "Test Connection".
- **Expected Result:**
  - Form field validation highlights errors (invalid port or required host field).
  - Invalid credentials test returns an alert detailing HTTP 401 Unauthorized or connection failure.
  - Server cannot be saved until validation requirements pass.

---

### `[TC-SRV-004]` Edit Server Settings & Keychain Password Update
- **Type / Priority:** `Regression`
- **Preconditions:** At least one server saved in Loza.
- **Steps:**
  1. Go to Server Management list.
  2. Swipe left on an existing server row and tap "Edit" (or long press and select "Edit").
  3. Verify `ServerEditView` is pushed into the navigation stack (with leading `< Servers` and trailing blue checkmark button).
  4. Change the server Name and update the password field.
  5. Tap the blue checkmark button.
  6. Return to Torrent List and trigger refresh.
- **Expected Result:**
  - Pushed view dismisses cleanly back to `ServerListView`.
  - Updated server title is reflected in the navigation header.
  - Updated password in `KeychainService` is used for subsequent RPC requests without authentication failure.

---

### `[TC-SRV-005]` Multi-Server Switching via Toolbar Menu
- **Type / Priority:** `Smoke`
- **Preconditions:** At least two distinct servers saved (e.g., `Home NAS` and `Seedbox VPS`) and active background polling running.
- **Steps:**
  1. From `TorrentListView`, tap the `server.rack` icon in the leading toolbar.
  2. Keep the menu open for at least 5 seconds (spanning multiple 2.5s polling cycles) and review the list of configured servers:
     - All server names are vertically aligned in a uniform column.
     - The currently active server (`Home NAS`) displays a checkmark icon aligned with the action icons below the divider.
     - Inactive servers reserve identical icon space, keeping all server names and action titles in a shared column without text wrapping.
  3. Select `Seedbox VPS`.
- **Expected Result:**
  - While the menu bubble is open, background polling updates do not cause the menu items to flicker, reload, or play refresh animations (`ServerSelectionMenuView` `Equatable` isolation).
  - Navigation bar title immediately changes to `Seedbox VPS`.
  - Active server state in `AppEnvironment` switches.
  - Torrent list immediately refreshes with torrents belonging to `Seedbox VPS`.
  - Header aggregate speeds update to reflect `Seedbox VPS`.

---

### `[TC-SRV-006]` Delete Active vs Inactive Server
- **Type / Priority:** `Regression`
- **Preconditions:** Two servers configured (`Server A` active, `Server B` inactive).
- **Steps:**
  1. Open Server Management.
  2. Swipe left on `Server B` and tap "Delete". Verify `Server A` remains active.
  3. Swipe left on `Server A` (active) and tap "Delete".
- **Expected Result:**
  - Deleting `Server B` leaves `Server A` untouched.
  - Deleting active `Server A` removes its credentials from Keychain, and the app gracefully falls back to empty state or remaining configured server without crashing.

---

### `[TC-SRV-007]` Password Visibility Toggle in Server Configuration
- **Type / Priority:** `Regression`
- **Preconditions:** `ServerEditView` presented (either via "Add Server" or "Edit Server").
- **Steps:**
  1. Navigate to the "Authentication" section in `ServerEditView`.
  2. Tap in the Password field and type a password (e.g., `SecretPass123`).
  3. Verify the characters are initially masked with dots and the trailing icon shows `eye` with accessibility label "Show Password".
  4. Tap the `eye` icon button.
  5. Verify the password text becomes visible (`SecretPass123`) and the trailing icon changes to `eye.slash` with accessibility label "Hide Password".
  6. Verify the keyboard does not dismiss and cursor focus is retained in the password field.
  7. Tap the `eye.slash` icon button again.
  8. Verify the characters are masked once more and the icon toggles back to `eye`.
  9. Tap "Test Connection" or "Save" and verify the password value is transmitted/saved accurately regardless of visible or masked state.
- **Expected Result:**
  - Password seamlessly switches between masked (`SecureField`) and plaintext (`TextField`) without data loss, keyboard flicker, or focus loss.
  - VoiceOver correctly announces "Show Password" when masked and "Hide Password" when revealed across all 6 supported locales.
  - Correct password is stored in Keychain on save.

---

### `[TC-SRV-008]` Add Demo / Simulated Server Flow
- **Type / Priority:** `Functional`
- **Preconditions:** App running in Simulator or on device with no servers configured, or from Server Management sheet.
- **Steps:**
  1. From empty state or Server Management (`ServerListView`), tap "Add First Server" (or "Add Server").
  2. Enter test server configuration: Name: `Home NAS`, Host: `192.168.1.100` (or `Seedbox VPS` / `10.0.0.5`).
  3. (Optional) Tap "Test Connection" and verify connection succeeds with green checkmark indicator ("Connection Successful") and active torrent stats.
  4. Tap the save checkmark in toolbar.
- **Expected Result:**
  - Server is saved and activated.
  - Main torrent list immediately populates with the 10 sample legal open-source torrents (Alpine Linux, Ubuntu Desktop, Fedora Workstation, Arch Linux, LibreOffice, Blender, Debian, FreeBSD, Linux Mint, openSUSE).
  - Aggregate speeds in the bottom toolbar reflect active demo downloading and uploading speeds.
  - Interactive actions (pause, resume, swipe delete, open detail, add torrent) operate smoothly against the in-memory mock client.

---

## 3. Torrent List & Toolbar Filters (`TC-LST`)

### `[TC-LST-001]` Initial List Fetch & Default Sorting
- **Type / Priority:** `Smoke`
- **Preconditions:** Connected server with at least 3 torrents in various states.
- **Steps:**
  1. Open Loza on `TorrentListView`.
  2. Wait for RPC `torrent-get` response.
- **Expected Result:**
  - While awaiting the initial `torrent-get` response, `TorrentListView` displays `ProgressView("Loading Torrents...")` instead of `"No Torrents"`.
  - Once loaded, all torrents display in clean card rows showing name, progress bar, formatted size, and status badge.
  - Torrents are sorted alphabetically (or according to default active sort).
  - No UI jumping or flicker during periodic polling updates.

---

### `[TC-LST-002]` Filter Popover, Folder Grouping & Multi-Select Statuses
- **Type / Priority:** `Smoke`
- **Preconditions:** A connected server with downloading, seeding, stopped and error torrents.
- **Steps:**
  1. Open the existing filter button immediately left of +. Record the popover bounds on the same device and text-size setting.
  2. Toggle Group by Folders; verify the popover stays open. Toggle it off and on again.
  3. Select Downloading and Seeding; observe multi-select checkmarks and counters.
  4. Close the popover by tapping outside it. Open a folder, reopen filters, and tap Reset Filters.
- **Expected Result:**
  - One compact grouping toggle replaces the old flat Folders multi-select. Status, Tags and Trackers retain OR within each group and AND across groups.
  - Popover sizing remains minWidth 250, maxWidth 320, maxHeight 400, with the existing compact popover adaptation and scrolling. No toolbar button or mode selector below the navbar is added.
  - Grouping alone does not activate the filter badge. Selected filter rows keep their fixed trailing checkmark slot and existing title/counter alignment.
  - Reset dismisses the popover and clears status/tag/tracker selections while preserving grouping, the open folder and any search query.

---

### `[TC-LST-003]` Native Global Search & Folder Paths on Results
- **Type / Priority:** `Smoke`
- **Preconditions:** Torrents exist in multiple root branches; grouping is enabled and a nested folder is open.
- **Steps:**
  1. Activate the native search field and enter a torrent name that also matches a torrent in another root branch.
  2. Inspect search cards, open a matching torrent detail and navigate back.
  3. Clear the query using the native clear control. Repeat with a whitespace-only query.
- **Expected Result:**
  - Search returns a naturally sorted flat list from the entire active server, narrowed by current statuses/tags/trackers. The starting folder does not limit matches.
  - Every search card shows normalized downloadDir as secondary text; missing/blank paths show No Folder. Identical leaf folder names remain distinguishable by their paths, and VoiceOver can read the full path.
  - Folder rows, breadcrumbs and folder bulk actions are absent during search; individual torrent actions remain available. No extra title or description is added below the navbar.
  - Returning from detail preserves the query and results. Clearing/blanking the query restores the previous folder and grouping; if that real folder disappeared, restore its nearest existing ancestor.
  - Native search presentation, keyboard and accessibility remain usable after navigation and pull-to-refresh.

---

### `[TC-LST-004]` Manual Pull-to-Refresh
- **Type / Priority:** `Smoke`
- **Preconditions:** Connected server on `TorrentListView`.
- **Steps:**
  1. Drag torrent list down until refresh spinner appears.
  2. Release to trigger refresh.
- **Expected Result:**
  - Native iOS refresh control spins.
  - App sends immediate `torrent-get` & `session-stats` RPC.
  - Spinner dismisses cleanly once response arrives.

---

### `[TC-LST-005]` Aggregate Speed Indicator in Bottom Bar
- **Type / Priority:** `Regression`
- **Preconditions:** Active server with active download and/or upload activity.
- **Steps:**
  1. Look at the bottom toolbar (`ToolbarItem(placement: .bottomBar)`).
  2. Verify download speed (`↓ <rate>`) and upload speed (`↑ <rate>`).
- **Expected Result:**
  - Speed indicator displays units formatted dynamically (`B/s`, `KB/s`, or `MB/s`, localized `Б/с` or `o/s`).
  - Text is not truncated or squished on both compact iPhone and large iPad screens.

---

### `[TC-LST-006]` List Viewport & Section Navigation Insets
- **Type / Priority:** `Regression`
- **Preconditions:** Enough torrents/folders to scroll; exercise both flat and folder modes.
- **Steps:**
  1. Scroll the list vertically in both modes.
  2. Navigate through several folder levels, then activate and clear native search.
- **Expected Result:**
  - No obsolete filter bar, mode switch, large title/description or custom search inset appears below the navbar.
  - Folder breadcrumbs belong to the native pinned section header; flat/search modes do not reserve a blank header area.
  - The vertical scroll indicator and content respect native bar boundaries and the existing connection-toast inset.

---

### `[TC-LST-007]` Compound Filters, Folder Scope & Global Search
- **Type / Priority:** `Regression`
- **Preconditions:** Torrents with varied statuses, tags and trackers exist in multiple folders and nested descendants.
- **Steps:**
  1. Select two statuses, two tags and one tracker; open a folder.
  2. Inspect direct torrents, child folders and child counters. Enter a matching search query.
  3. Clear the query; reset filters.
- **Expected Result:**
  - OR applies within status/tag/tracker groups, AND across groups. Ordinary folder browsing additionally scopes to that branch; no hidden legacy folder multi-select remains.
  - A child count is the number of matching torrents recursively, including descendants; zero-match child rows are hidden. Direct torrents are not duplicated from subfolders.
  - Global search applies the same filters across all branches. Clearing it returns to the same folder; reset preserves that folder and mode.

---

### `[TC-LST-008]` Zero Matches, Filter Reset & Preserved Folder Context
- **Type / Priority:** `Regression`
- **Preconditions:** A nested folder exists in the complete server snapshot and can be made empty by filter selection.
- **Steps:**
  1. While inside the folder, select filters with no matches there.
  2. Tap Change Filters, adjust the selection, then repeat and tap Reset Filters.
  3. Search for a globally absent name; reset status/tag/tracker filters while keeping that query.
- **Expected Result:**
  - Filtered emptiness does not navigate away. The folder empty state explains the selection, keeps ancestor navigation visible, and offers Change Filters opening the same popover.
  - No zero-target bulk action sends an RPC. Reset restores matching contents in the same folder without clearing grouping or query.
  - Global zero-search results use the search empty state without folder breadcrumbs. Reset may leave zero results because the query remains; clearing the native query restores folder browsing.
  - Only disappearance from the complete server tree after actual removal/movement triggers automatic ancestor fallback.

---

### `[TC-LST-009]` Compact Tag Badges in Torrent List Card
- **Type / Priority:** `Smoke`
- **Preconditions:** Active server with torrents having tags assigned.
- **Steps:**
  1. Open `TorrentListView` with an active server.
  2. Locate a torrent card with 1 or 2 tags assigned.
  3. Locate a torrent card with 3 or more tags assigned.
- **Expected Result:**
  - For torrents with 1 or 2 tags, small capsule badges appear right-aligned in the card header row across from `statusBadge`.
  - For torrents with 3+ tags, the first 2 tags are displayed alongside a `+N` badge (e.g. `+2`).
  - Badges use secondary fill without crowding out the status badge or expanding the row height unnecessarily.

---

### `[TC-LST-010]` Initial Connection Failure State & Auto-Retry Recovery
- **Type / Priority:** `Regression`
- **Preconditions:** Active server configured, but daemon is unreachable or offline (e.g., VPN disconnected or host stopped).
- **Steps:**
  1. Cold-launch Loza (or switch to the unreachable server) and observe `TorrentListView`.
  2. Wait for the 10-second RPC request timeout to expire.
  3. Tap `"Try Again"` on the connection error view while the server is still offline.
  4. Bring the server back online (or reconnect VPN) without tapping anything, and wait up to one polling cycle (`2.5s`).
- **Expected Result:**
  - During the initial request, `ProgressView("Loading Torrents...")` is shown (never `"No Torrents"`).
  - After timeout, `ContentUnavailableView` appears with `"Connection Failed"`, the localized error description, and a `"Try Again"` button; **neither** the floating connection toast pill nor `"No Torrents"` is shown.
  - Tapping `"Try Again"` shows `ProgressView("Loading Torrents...")` while retrying.
  - While idle on the error view, background polling retries silently without flickering back to the full-screen loader; once connectivity returns, the view transitions automatically to the loaded torrent list (or `"No Torrents"` if the server genuinely has 0 torrents). Subsequent connection errors after initial load use the persistent floating connection toast pill in `ContentView` (top under navigation bar on compact iPhone, bottom-centered on regular iPad/Mac).

---

### `[TC-LST-011]` Folder Tree, Path Identity & Unknown Directories
- **Type / Priority:** `Regression`
- **Preconditions:** Controlled fixtures contain /downloads/Linux, /downloads/Linux/, /downloads/Linux/Ubuntu, /downloads/Linux-old, /disk2/Linux, /, nil/blank paths, distinct absolute/relative paths, and byte-distinct canonically equivalent Unicode directory names (NFC and NFD).
- **Steps:**
  1. Enable grouping and inspect roots, normalized counts and unknown-path group.
  2. Open Linux, its Ubuntu child and a different root with the same leaf name.
  3. Move/remove the final torrent of the current folder on the server and refresh.
- **Expected Result:**
  - Equivalent slash-normalized paths share identity; Linux and Linux-old remain separate, as do identical basename folders under distinct parents. Remote directory identity uses normalized UTF-8 bytes: visually equivalent NFC/NFD names retain separate IDs, counters and destructive targets.
  - With multiple roots, the initial level shows named root branches without an extra universal / row; torrents stored directly in / appear there as direct torrent cards. A sole known root branch opens automatically at its compressed destination, showing direct torrent cards and children.
  - Unknown paths remain accessible under No Folder. Absolute and relative trees never merge by basename.
  - A genuinely removed current node selects the nearest existing ancestor, then root if none remains. A failed fetch does not erase cached folders.

---

### `[TC-LST-012]` Large Server Tree, Popover & Polling Performance
- **Type / Priority:** `Regression`
- **Preconditions:** At least 350 legal torrents in 50 folders, with active transfers.
- **Steps:**
  1. Repeatedly open/close the existing filter popover during polling; toggle grouping and scroll folder rows.
  2. Verify counts, combine filters/search, rename a matching torrent and reorder/move torrents on the server.
  3. Exchange torrents between two existing directories in one server snapshot; later remove the final torrent of an open directory.
- **Expected Result:**
  - Popover keeps its previous size and remains responsive without crashes. Reading prepared rows/counters does not repeatedly rebuild the path tree.
  - Transfer-only changes update cards without invalidating prepared folder rows/counts or changing compressed boundaries.
  - Metadata changes update rows, counters and natural sorting without stale cached results; directories that still exist preserve navigation when ownership of their torrents changes.
  - Actual disappearance selects an existing ancestor; filter-only emptiness does not.

---

### `[TC-LST-013]` Compressed Single-Child Paths
- **Type / Priority:** `Regression`
- **Preconditions:** Fixtures include /volume1/Downloads/Linux with its own torrent and children Ubuntu, Fedora, Office/LTS.
- **Steps:**
  1. Inspect root and open volume1/Downloads/Linux.
  2. Open Office/LTS; change filters and allow transfer/status polling.
  3. Leave only one known root branch, then restore a second root; also test a sole leaf folder, a neighboring No Folder group, and a torrent stored directly in /.
- **Expected Result:**
  - Chains with one child and no direct torrent are one row joined by /. Opening the row reaches its final node.
  - Compression stops on a direct torrent, multiple children or a leaf. Filters and transfer/status-only changes do not change these boundaries.
  - A sole known root branch opens automatically at its compressed destination. Its name is the first breadcrumb; there is no extra Folders level or wrapper folder row. A leaf root shows its torrent cards immediately.
  - Root selection uses the full tree, never filtered matches. A second root, neighboring No Folder group, or direct / torrents preserve the universal root so no content becomes inaccessible. Adding a second root preserves the open folder and exposes universal-root navigation.

---

### `[TC-LST-014]` Breadcrumb Navigation, Long Paths & Empty States
- **Type / Priority:** `Regression`
- **Preconditions:** A deeply nested branch with long names; exercise Dynamic Type and VoiceOver.
- **Steps:**
  1. Navigate into several displayed levels and tap an earlier breadcrumb or the pinned root control.
  2. Filter current contents to zero and navigate to an ancestor; open a torrent detail and return.
  3. Move between a lowercase root name and child names containing uppercase letters; compare header height before entering, inside the child, and after returning.
- **Expected Result:**
  - The section header keeps fast ancestor navigation available, including in the filtered-empty state. Combined levels remain one item; long paths scroll horizontally and root stays accessible through its folder icon. The generic Folders text is not shown; the control retains its localized accessibility label.
  - Current folder is announced appropriately; returning from detail preserves folder/filter/query context.
  - Breadcrumb items stay packed against the leading edge with consistent gaps: a short root name does not reserve the entire 180-point maximum width. Long root names remain capped and truncated, while descendants scroll horizontally.
  - The header uses the same 26-point content height at every depth plus 6 points of padding above and below. The content height scales with Dynamic Type and does not change with letter case or the appearance of the descendant scroll view. Navigation does not shift the header or the start of the first row.
  - There is no extra top content margin below the navigation bar. The header supports accessibility text sizes without changing popover sizing or adding a separate navigation panel. A selected sole root uses readable primary text, not a dimmed disabled button.

---

### `[TC-LST-015]` Folder Preference, Real Disappearance & Server Switching
- **Type / Priority:** `Regression`
- **Preconditions:** Two servers with overlapping torrent IDs and different directories.
- **Steps:**
  1. Enable grouping, enter a folder and relaunch. Disable/re-enable grouping.
  2. Switch servers while inside a folder or while a request is in flight. Remove/move all torrents from the current node on the server.
- **Expected Result:**
  - Grouping preference persists globally; the open path is not persisted between launches. Explicitly disabling grouping resets the path to root.
  - Changing server resets folder/query/filter/pending alert state, including single-torrent delete and rename prompts. Old requests cannot overwrite the new server snapshot or errors.
  - A real missing node falls back to its nearest existing ancestor within the current browsing root; zero matches from filters preserve the node. If only one known root branch remains, it becomes the browsing root automatically; an empty tree returns to the universal root.

---

### `[TC-LST-016]` Global Search Context & Individual Result Actions
- **Type / Priority:** `Regression`
- **Preconditions:** Open a nested folder; another root and an unknown-path group contain matching legal torrents.
- **Steps:**
  1. Search across roots; inspect full folder paths and No Folder fallback. Apply status/tag/tracker filters.
  2. Swipe a result to pause, rename or delete; cancel delete. Open detail and return.
  3. While search is active, remove the saved origin folder on the server, then clear the query.
- **Expected Result:**
  - Results are flat and global, with no folder bulk controls or breadcrumb header. Individual delete retains the existing single-torrent confirmation dialog.
  - The query and filters survive detail/back. Clearing the query restores the origin, or the nearest real ancestor if the origin disappeared.
  - Whitespace-only queries restore the ordinary selected presentation; reset keeps the query and updates only filter selection.

---

## 4. Torrent Operations & Actions (`TC-ACT`)

### `[TC-ACT-001]` Resume Paused Torrent
- **Type / Priority:** `Smoke`
- **Preconditions:** At least one torrent in paused/stopped state.
- **Steps:**
  1. Swipe leading-to-trailing on a paused torrent row (or tap resume in context menu/detail).
  2. Observe action button and trigger "Resume".
- **Expected Result:**
  - Haptic feedback fires.
  - RPC method `torrent-start` is dispatched.
  - Torrent status badge transitions from Paused to Downloading/Seeding.

---

### `[TC-ACT-002]` Pause Active Torrent
- **Type / Priority:** `Smoke`
- **Preconditions:** At least one active downloading/seeding torrent.
- **Steps:**
  1. Swipe on the torrent or tap "Pause" in context menu/detail.
- **Expected Result:**
  - RPC method `torrent-stop` is sent.
  - Torrent status transitions to Paused.
  - Speed drops to zero and aggregate speed updates.

---

### `[TC-ACT-003]` Swipe-to-Delete Confirmation Action Sheet
- **Type / Priority:** `Smoke`
- **Preconditions:** At least one torrent in the list.
- **Steps:**
  1. Swipe left on a torrent row to reveal red "Delete" action.
  2. Tap "Delete".
  3. Observe the `.confirmationDialog` Action Sheet with title and message specifying the torrent name.
  4. Tap "Delete Torrent Only".
- **Expected Result:**
  - The row remains anchored in the list while the confirmation dialog is open.
  - RPC `torrent-remove` is dispatched with `delete-local-data: false`.
  - Torrent is removed from list.

---

### `[TC-ACT-004]` Dismiss Delete Confirmation Dialog (Cancel)
- **Type / Priority:** `Regression`
- **Preconditions:** Any torrent displayed in the list.
- **Steps:**
  1. Swipe left and tap "Delete" to present confirmation dialog.
  2. Tap "Cancel" (or tap outside sheet).
- **Expected Result:**
  - Dialog dismisses.
  - Torrent remains in the list intact.
  - No swipe visual glitch or disappearing cell.

---

### `[TC-ACT-005]` Delete Torrent and Local Data
- **Type / Priority:** `Regression`
- **Preconditions:** Any torrent displayed in the list.
- **Steps:**
  1. Swipe left and tap "Delete".
  2. Tap "Delete Torrent and Data" (destructive action).
- **Expected Result:**
  - RPC `torrent-remove` is dispatched with `delete-local-data: true`.
  - Torrent and its downloaded files are deleted from the Transmission server.

---

### `[TC-ACT-006]` Swipe-to-Rename Torrent in Torrent List
- **Type / Priority:** `Smoke`
- **Preconditions:** Any torrent displayed in `TorrentListView`.
- **Steps:**
  1. Swipe left on a torrent row (no context menu on long press) and tap the blue "Rename" action next to "Delete".
  2. Verify the alert is titled "Rename Torrent" and pre-filled with `torrent.name`.
  3. Test invalid inputs (empty string, `"."`, `".."`, `"folder/name"`, or unchanged name) and observe the "Rename" button state.
  4. Enter a valid new name and tap "Rename".
- **Expected Result:**
  - "Rename" action button in the alert stays disabled for empty, `.`, `..`, `/`-containing, or unchanged names.
  - While the `torrent-rename-path` request is in flight, a non-blocking inline `ProgressView` appears next to the status badge on that torrent card (and simultaneously in `TorrentDetailView` toolbar—plus the single file row for 1-file torrents—if opened) and duplicate/conflicting renames for that torrent are disabled across both screens.
  - Upon server confirmation, `torrent.name` updates (renaming the single file for 1-file torrents or root folder for multi-file torrents), success haptic fires, and the list (plus Split View detail if open) refreshes in place.
  - If the server returns an error, the previous name remains intact and a dismissible floating action error toast pill (`Close` button / edge swipe) is displayed without being cleared by background polling.

---

### `[TC-ACT-007]` Folder Batch Pause / Resume by Filtered Majority
- **Type / Priority:** `Regression`
- **Preconditions:** A branch has direct/descendant stopped, active and queued torrents, plus hidden filter mismatches.
- **Steps:**
  1. Swipe a folder leading edge with majority stopped, majority running, and an equal split. Repeat with filters active.
  2. Trigger the action, repeat rapidly and poll while the request is delayed. Simulate a server failure.
- **Expected Result:**
  - More than half of matching IDs stopped selects Resume All; otherwise Pause All, including 50/50. Queued/checking count as not stopped.
  - With filters, the label names the matching count and only matching direct/descendant IDs are sent in one batch RPC. Hidden torrents are unchanged.
  - A tap synchronously captures the visible row target IDs, client and server generation. Queued execution cannot expand that set or switch its server. Repeated/overlapping actions do not duplicate RPCs. Pending status is not reverted by older polls; a status-filtered empty branch retains navigation.
  - Failure restores authoritative statuses, releases only the operation reservation and shows the existing action error.

---

### `[TC-ACT-008]` Folder Delete Alert, Data Options & Frozen Target Set
- **Type / Priority:** `Regression`
- **Preconditions:** A folder has multiple matching torrents and some excluded by filters.
- **Steps:**
  1. Swipe left and tap Delete; inspect folder, matching count, descendant wording and both deletion options. Cancel.
  2. Open again; while alert is visible, add a torrent, move an original target out/back and change another target so it stops matching.
  3. Confirm Torrents Only; repeat with Torrents and Data; test failure and a zero remaining target set.
- **Expected Result:**
  - A full swipe never deletes directly. Native alert provides Delete Torrents Only, Delete Torrents and Data, Cancel; cancel sends no RPC.
  - New targets never enter the confirmed set; removed/moved/nonmatching IDs can only shrink it and do not re-enter. The already-visible native alert updates its count in place; destructive buttons become disabled when the set is empty or a conflicting operation is active. Zero remaining targets cannot send an empty/all-torrents RPC.
  - One batch remove carries delete-local-data false/true respectively. Nothing is removed from UI before server success; errors retain/reconcile rows.
  - Unmatched/new torrents keep the branch in the full tree. An empty real node falls back to an ancestor. Physical deletion of an arbitrary server directory or unrelated files is not implied.

---

### `[TC-ACT-009]` Overlapping Actions, Server Generation & Split View Selection
- **Type / Priority:** `Regression`
- **Preconditions:** Use iPad Split View and two servers with the same torrent IDs; delayed/error RPC fixture available.
- **Steps:**
  1. Keep a torrent detail visible; start a folder operation covering it and attempt single start/stop/delete and torrent/file rename.
  2. Reverse the order by starting a single mutation/rename before the folder action.
  3. Switch server while an old operation/poll is suspended; then release it. Delete a selected torrent through its folder.
- **Expected Result:**
  - Conflicting mutations are disabled and guarded at the ViewModel boundary; disjoint operations remain possible.
  - Completion/release/error of an old-generation operation cannot clear or mutate a new-generation operation with the same IDs. This includes detail tag callbacks, rename callbacks after their refresh await, queued single-torrent prompts and folder actions; a stale detail delete cannot report success or dismiss a new selection.
  - Confirmed removal clears the stale Split View selection; failed or canceled deletion does not falsely remove it.

---

## 5. Torrent Details (`TC-DET`)

### `[TC-DET-001]` Detail Navigation (iPhone & iPad)
- **Type / Priority:** `Smoke`
- **Preconditions:** Connected server with torrents.
- **Steps:**
  1. Tap any torrent card in `TorrentListView`.
- **Expected Result:**
  - On iPhone: pushes `TorrentDetailView` into `NavigationStack`.
  - On iPad: updates detail view column in `NavigationSplitView`.
  - Title shows torrent name.

---

### `[TC-DET-002]` Summary Section Metrics
- **Type / Priority:** `Smoke`
- **Preconditions:** `TorrentDetailView` open for active torrent.
- **Steps:**
  1. Inspect Summary section.
- **Expected Result:**
  - Progress bar shows exact completion percentage.
  - Downloaded / Uploaded amounts and total size formatted properly (`MB`, `GB`).
  - Transfer speeds (DL / UL), Ratio, and ETA formatted into human-readable strings.

---

### `[TC-DET-003]` Files Tab Display
- **Type / Priority:** `Regression`
- **Preconditions:** Detail view open for multi-file torrent (e.g. Linux distribution ISO or album).
- **Steps:**
  1. Select "Files" tab/picker.
  2. Scroll through files list.
- **Expected Result:**
  - File names, sizes, and individual completion progress are accurately displayed.
  - Fast rendering without UI lag on torrents with 50+ files.

---

### `[TC-DET-004]` Peers Tab Display
- **Type / Priority:** `Regression`
- **Preconditions:** Detail view open for active torrent connected to peers.
- **Steps:**
  1. Select "Peers" tab/picker.
- **Expected Result:**
  - Displays list of connected peers.
  - Each peer row shows IP address, client name, flags (e.g., `D`, `U`), and transfer rates.

---

### `[TC-DET-005]` Detail Toolbar Delete Action
- **Type / Priority:** `Smoke`
- **Preconditions:** `TorrentDetailView` open.
- **Steps:**
  1. Tap the trash can button (`trash`) in the detail navigation bar.
  2. Confirm deletion in the action sheet.
- **Expected Result:**
  - Action sheet appears anchored to toolbar.
  - Confirming deletion removes torrent and pops detail view back to `TorrentListView`.

---

### `[TC-DET-006]` Unified Status Header & Progress Bar
- **Type / Priority:** `Smoke`
- **Preconditions:** `TorrentDetailView` open for a torrent in any state (downloading, seeding, paused).
- **Steps:**
  1. Observe the "Status" ("Статус") section at the top of the detail screen.
- **Expected Result:**
  - The status badge (e.g. `🟢 Seeding` / `Роздача`), completion percentage (`100.0%`), and horizontal progress bar are unified inside the top cell of the section without a table divider separating them.
  - No awkward empty row or excessive vertical dead space exists between the status badge and the progress bar.
  - The progress bar tint matches the torrent state (e.g. `Color.seedingProgress` during seeding, `.accentColor` during download, `.tertiaryLabel` when stopped, `.red` on error).

---

### `[TC-DET-007]` Tracker and Server Location Display
- **Type / Priority:** `Smoke`
- **Preconditions:** `TorrentDetailView` open for any active or completed torrent.
- **Steps:**
  1. Scroll down to the "Information" ("Інформація") section.
  2. Inspect the "Tracker" ("Трекер") row.
  3. Inspect the "Location" ("Розташування") row.
- **Expected Result:**
  - The Tracker row displays the clean host/domain of the primary announce URL (e.g. `toloka.to`), or `"—"` if none.
  - The Location row displays the complete, non-truncated server filesystem path (`downloadDir/name`) formatted in monospaced font with text selection enabled.
  - No copy button clutter is present on the location row.

---

### `[TC-DET-008]` Dynamic Tag Editing and Removal in Torrent Details
- **Type / Priority:** `Smoke`
- **Preconditions:** `TorrentDetailView` open for any torrent.
- **Steps:**
  1. Scroll to the "Tags" ("Теги") section in `TorrentDetailView`.
  2. Enter a new tag name into the "Add tag..." field and press Return (or tap `+`).
  3. Tap a suggested tag pill from "Suggested Tags" if available.
  4. Tap the remove `(x)` button on an existing tag capsule.
  5. If the network is unavailable or returns an error, observe the response.
- **Expected Result:**
  - Added tag immediately appears as a blue capsule chip and triggers RPC `torrent-set` with the new labels array.
  - Suggested tag is added with a single tap and removed from the suggestions row.
  - Removing a tag removes the capsule chip and triggers RPC `torrent-set` with the remaining labels. Removing the last tag sends `labels: []` to clear all tags.
  - If network request fails, the optimistic update is rolled back to previous state and a dismissible floating action error toast pill (`Close` button / edge swipe) is displayed in `ContentView` (top under navigation bar on iPhone, bottom-centered on iPad/Mac).

---

### `[TC-DET-009]` Rename Torrent from Detail Toolbar
- **Type / Priority:** `Smoke`
- **Preconditions:** `TorrentDetailView` open for any single-file or multi-file torrent (on iPhone push navigation or iPad/Mac Split View).
- **Steps:**
  1. Tap the `pencil` ("Rename Torrent") button in the top trailing toolbar between Play/Pause and Delete.
  2. Enter a valid new name and confirm "Rename".
- **Expected Result:**
  - While `torrent-rename-path` is executing, the toolbar `pencil` icon is replaced with a non-blocking `ProgressView` (synchronized with the card `ProgressView` in `TorrentListView`, and with the single file row for 1-file torrents) and all conflicting rename actions on this torrent are disabled across both views.
  - On completion, `TorrentDetailView` refreshes (`torrent.name` in navigation title updates; for 1-file torrents the single row in `Files` also updates; for multi-file torrents the root folder prefix across `Files` updates).
  - The updated torrent is immediately propagated to `TorrentListView` (including the sidebar in Split View) via `onTorrentRenamed`.

---

### `[TC-DET-010]` Rename Individual File via Swipe & Context Menu
- **Type / Priority:** `Regression`
- **Preconditions:** `TorrentDetailView` open with at least one file in the `Files` section.
- **Steps:**
  1. Trigger "Rename" on a file row either via trailing swipe or via long press (right-click on macOS) `.contextMenu`.
  2. Observe the pre-filled text in the "Rename File" alert for a nested file (e.g., `MyAlbum/CD 1/01.flac`).
  3. Enter a new file name (e.g., `Track 01.flac`) and tap "Rename".
- **Expected Result:**
  - The alert pre-fills only the base filename (`01.flac`), hiding parent directory prefixes.
  - While `torrent-rename-path` is executing, a compact inline `ProgressView` replaces the file's percentage label on that row, torrent-level rename in `TorrentListView` swipe and `TorrentDetailView` toolbar is disabled for that torrent (for 1-file torrents, the toolbar and list card also show `ProgressView`), and other file rename actions on the torrent are disabled.
  - On completion for a multi-file torrent, only that file updates (`MyAlbum/CD 1/Track 01.flac`) while `torrent.name` stays unchanged; for a single-file torrent, both the file and `torrent.name` update and sync to the list.

---

### `[TC-DET-011]` Unified Floating Error Toast Pills & Adaptive Split View Behavior
- **Type / Priority:** `Regression`
- **Preconditions:** `TorrentListView` has loaded torrents (`hasLoadedOnce == true`), then server connectivity fails so the persistent connection toast pill (`"Try Again"`) is visible in `ContentView`.
- **Steps:**
  1. Tap any cached torrent in `TorrentListView` to open `TorrentDetailView` (on iPhone push navigation or iPad/Mac `NavigationSplitView`) while the server is still unreachable or timing out.
  2. Scroll both the torrent list and detail list (e.g., to Files/Peers), and observe the connection toast pill placement on iPhone (compact width, avoiding bottom search pill) vs iPad Split View (regular width, both with sidebar visible and collapsed).
  3. Trigger a failing user action (e.g., rename error or tag update error) and test dismissing it via the `"Close"` (`xmark`) button or edge swipe (upward on iPhone, downward on iPad/Mac) while connection pill stays visible.
  4. Restore server connectivity and wait for polling (or tap `"Try Again"` on the connection toast pill) to succeed.
- **Expected Result:**
  - Only **one** centered floating connection toast pill renders in `ContentView` (top below navigation bar on iPhone so it never overlaps the bottom search bar, with matching top scroll content margin so the first card/section starts cleanly below the pill at rest; bottom-centered on iPad/Mac without duplicating across sidebar and detail columns), stays pinned during scrolling, and cannot be manually dismissed while the server is unreachable.
  - Action failures render a separate dismissible action toast pill alongside the connection pill (if present), persist across background polling ticks, and dismiss cleanly via `"Close"` or edge swipe without hiding the connection pill.
  - Once connectivity recovers and polling or `"Try Again"` succeeds in either `TorrentDetailView` or `TorrentListView`, the connection toast pill clears automatically via `AppEnvironment`.

---

### `[TC-DET-012]` Torrent Comment Display and External Link Opening
- **Type / Priority:** `Regression`
- **Preconditions:** `TorrentDetailView` open for a torrent.
- **Steps:**
  1. Scroll down to the "Information" ("Інформація") section for a torrent whose `.torrent` metadata `comment` contains an `http`/`https` URL (e.g. `https://ubuntu.com/download/desktop` or a tracker release URL).
  2. Tap the **Comment** ("Коментар") value, or long-press it to open the context menu.
  3. Inspect a torrent whose `comment` contains plain non-URL text (e.g. `"Official Fedora Workstation release"`).
  4. Inspect a torrent whose `comment` is empty or whitespace-only.
- **Expected Result:**
  - When `comment` contains a valid `http`/`https` URL, the **Comment** row renders the text as a clickable link with an external-link icon (`arrow.up.right.square`); tapping it opens the URL in the external browser (Safari), and long-pressing offers **"Copy Comment"** ("Копіювати коментар").
  - When `comment` contains plain text without an `http`/`https` URL, the **Comment** row renders as non-clickable selectable text.
  - When `comment` is empty, whitespace-only, or omitted by the server, the **Comment** row is omitted from the "Information" section.

---

## 6. Add Torrent Flows (`TC-ADD`)

### `[TC-ADD-001]` Present Add Torrent Sheet
- **Type / Priority:** `Smoke`
- **Preconditions:** `TorrentListView` loaded with active server.
- **Steps:**
  1. Tap `+` button in trailing navigation bar.
- **Expected Result:**
  - `AddTorrentView` presents modally as a sheet with leading `xmark` (Cancel) and trailing blue `checkmark` (Add).
  - Focus is readily available, showing options for Magnet Link and .torrent file import.

---

### `[TC-ADD-002]` Add Torrent via Magnet Link
- **Type / Priority:** `Smoke`
- **Preconditions:** `AddTorrentView` open, valid magnet URI copied to clipboard.
- **Steps:**
  1. Paste valid magnet URI (e.g. `magnet:?xt=urn:btih:...`).
  2. Toggle "Start when added" switch ON.
  3. Tap the blue checkmark button.
- **Expected Result:**
  - Success haptic feedback fires.
  - RPC method `torrent-add` sent with `filename: <magnetUri>` and `paused: false`.
  - Sheet dismisses and new torrent appears in `TorrentListView`.

---

### `[TC-ADD-003]` Invalid Magnet URI Validation
- **Type / Priority:** `Regression`
- **Preconditions:** `AddTorrentView` open.
- **Steps:**
  1. Enter invalid string (e.g., `https://example.com` or `plain text`) in magnet input.
  2. Tap "Add Torrent".
- **Expected Result:**
  - Inline error or alert indicates invalid magnet URI format.
  - No invalid RPC is dispatched to daemon.

---

### `[TC-ADD-004]` Import `.torrent` File via Document Picker
- **Type / Priority:** `Regression`
- **Preconditions:** Valid `.torrent` file saved in iOS Files / iCloud Drive.
- **Steps:**
  1. In `AddTorrentView`, tap "Choose .torrent File".
  2. System Document Picker presents.
  3. Select valid `.torrent` file.
  4. Tap "Add Torrent".
- **Expected Result:**
  - File data is securely accessed via security-scoped URL, read and converted to Base64 `metainfo`.
  - RPC `torrent-add` dispatched with `metainfo`.
  - Torrent added successfully.

---

### `[TC-ADD-005]` Deep Linking via `magnet://` URL Scheme
- **Type / Priority:** `Smoke`
- **Preconditions:** Loza installed; Safari or Notes open with clickable `magnet:?...` link.
- **Steps:**
  1. Tap the magnet link in Safari/Notes.
  2. System prompts "Open in Loza?". Tap Open.
- **Expected Result:**
  - Loza opens.
  - `AddTorrentView` is presented automatically with the magnet URL pre-filled.

---

### `[TC-ADD-006]` Custom Download Directory & History Suggestions
- **Type / Priority:** `Smoke`
- **Preconditions:** `AddTorrentView` open with an active server configured.
- **Steps:**
  1. Scroll to the "Download Location" ("Папка завантаження") section.
  2. Tap into the "Default (Server Settings)" text field to focus it.
  3. Enter a custom download path (e.g. `/downloads/movies`).
  4. Submit the torrent with a valid link or file.
  5. Open `AddTorrentView` again and tap on the "Download Location" text field.
  6. Observe recent suggestions and tap the previously entered path.
- **Expected Result:**
  - When the field gains focus and history exists, previous paths are displayed with a history icon (`clock.arrow.circlepath`) below the field.
  - Tapping an item fills the text field and clears keyboard focus.
  - Empty strings, whitespace, and placeholder strings (`"-"`, `"—"`) are never saved into history.
  - History is isolated to the active server.

---

### `[TC-ADD-007]` Adding Torrent with Custom and Comma-Separated Tags
- **Type / Priority:** `Smoke`
- **Preconditions:** `AddTorrentView` open with a valid magnet URL or file.
- **Steps:**
  1. Scroll to the "Tags" section.
  2. Type `linux` and tap Return or type a comma `,`.
  3. Observe that `linux` is converted into a capsule chip `[ linux ✕ ]` and the input field clears.
  4. Paste or type `isos, distros, 2026, ` into the tag input.
  5. Enter `uncommitted` without trailing comma or Return.
  6. Tap Add (trailing confirmation checkmark).
- **Expected Result:**
  - Comma-separated input parses into discrete capsules `[ isos ✕ ]`, `[ distros ✕ ]`, and `[ 2026 ✕ ]`.
  - Whitespace-only entries are discarded.
  - Duplicate tags (case-insensitive) are ignored.
  - The uncommitted text `uncommitted` is automatically committed into `tags` before dispatch.
  - The Transmission RPC request `torrent-add` includes `"labels": ["linux", "isos", "distros", "2026", "uncommitted"]`.

---

### `[TC-ADD-008]` Tag Suggestions and Removal in Add Torrent Modal
- **Type / Priority:** `Regression`
- **Preconditions:** `AddTorrentView` open, active server has existing tags (e.g. `movies`, `music`, `series`).
- **Steps:**
  1. Scroll to the "Tags" section and inspect "Suggested Tags".
  2. Tap `+ movies` in the suggestions row.
  3. Verify `movies` moves to the added tags row as `[ movies ✕ ]` and disappears from "Suggested Tags".
  4. Type `ser` in the tag input field.
  5. Verify "Suggested Tags" dynamically filters to show only `+ series`.
  6. Tap the `✕` button on `[ movies ✕ ]`.
- **Expected Result:**
  - Tapping a suggestion immediately adds it to active tags and provides tactile haptic feedback.
  - Suggestions filter dynamically matching the current search substring.
  - Tapping `✕` removes the tag capsule immediately and restores it to available suggestions.

---

### `[TC-ADD-009]` Open `.torrent` File via External App / Finder File Association
- **Type / Priority:** `Smoke`
- **Preconditions:** Loza installed on device or macOS; a valid `.torrent` file saved in Files, Downloads, or sent in Mail/Telegram.
- **Steps:**
  1. Locate the `.torrent` file in Files (iOS) or Finder (macOS).
  2. Double-click the file (macOS) or tap "Open in Loza" / tap file in browser download manager (iOS).
- **Expected Result:**
  - Loza launches (or comes to foreground).
  - `AddTorrentView` sheet presents automatically.
  - The torrent file name is displayed as selected, and the submit button is active.
  - Submitting successfully dispatches `torrent-add` with base64 `metainfo`.
  - Closing the sheet clears pending file data from memory.
  - If a temporary copy was in `Documents/Inbox/`, it is removed.

---

## 7. In-App Purchases / Tip Jar & Subscriptions (`TC-PUR`)

### `[TC-PUR-001]` StoreKit 2 Products Loading & Push Navigation from About
- **Type / Priority:** `Smoke`
- **Preconditions:** About screen opened (`server.rack` menu -> About).
- **Steps:**
  1. In `AboutView`, observe disclosure chevron on "Tip Jar" row and tap it.
  2. Verify `TipJarView` is pushed into the navigation stack with standard leading `< About` back button (no secondary sheet presented).
- **Expected Result:**
  - View pushes smoothly without sheet-over-sheet hierarchy.
  - StoreKit 2 queries 4 tip tiers (`$0.99`, `$1.99`, `$4.99`, `$9.99`) and monthly subscription (`$0.99/mo`).
  - Products display with localized prices and currency symbols matching user's Storefront.
  - Tapping `< About` pops back to `AboutView`.

---

### `[TC-PUR-002]` One-time Tip Purchase Flow
- **Type / Priority:** `Regression`
- **Preconditions:** `TipJarView` open in sandbox or StoreKit test environment.
- **Steps:**
  1. Tap one of the tip tiers (e.g. `☕️ Coffee`).
  2. Complete transaction in system payment sheet.
- **Expected Result:**
  - Success haptic fires and celebration overlay (confetti/sparkles) animates.
  - `PurchaseManager.hasEverTipped` updates to true.
  - `🌟 Supporter` badge displays on About screen.

---

### `[TC-PUR-003]` Supporter Monthly Subscription
- **Type / Priority:** `Regression`
- **Preconditions:** `TipJarView` open with non-subscribed user.
- **Steps:**
  1. Tap "Join Supporter Club" ($0.99/mo).
  2. Approve subscription in payment sheet.
- **Expected Result:**
  - Subscription entitlement verified via StoreKit 2 JWS.
  - Card updates to "Active Supporter ✅" with button to manage subscriptions.

---

### `[TC-PUR-004]` Restore Purchases & Error Handling
- **Type / Priority:** `Regression`
- **Preconditions:** `TipJarView` open.
- **Steps:**
  1. Tap "Restore Purchases".
  2. Alternatively, initiate a purchase and tap "Cancel" in the payment sheet.
- **Expected Result:**
  - Restore invokes `AppStore.sync()` and re-evaluates entitlements without crash.
  - User cancellation dismisses sheet cleanly without error banners.

---

### `[TC-PUR-005]` Direct Modal Presentation & Xmark Dismissal
- **Type / Priority:** `Smoke`
- **Preconditions:** `TorrentListView` visible.
- **Steps:**
  1. Tap `server.rack` menu in toolbar -> select "Support Loza".
  2. Verify `TipJarView` opens as a modal sheet with an `xmark` dismiss icon in the top bar trailing.
  3. Tap the `xmark` button.
- **Expected Result:**
  - Sheet dismisses cleanly returning to `TorrentListView`.

---

## 8. Localization & Tactile Haptics (`TC-LOC`)

### `[TC-LOC-001]` Ukrainian Language Verification (`uk`)
- **Type / Priority:** `Smoke`
- **Preconditions:** Device or simulator set to Ukrainian (`uk_UA`).
- **Steps:**
  1. Launch Loza and traverse `TorrentListView`, `TorrentDetailView`, `AddTorrentView`, and `AboutView`.
- **Expected Result:**
  - All labels, buttons, navigation titles, and status chips are rendered in natural Ukrainian.
  - Zero raw keys (e.g., `torrent_list_title`) visible.

---

### `[TC-LOC-002]` Multilingual Coverage (`en`, `de`, `fr`, `es`, `pl`)
- **Type / Priority:** `Regression`
- **Preconditions:** Simulator launched with `-AppleLanguages (<lang>)`.
- **Steps:**
  1. Test each supported language: German (`de`), French (`fr`), Spanish (`es`), Polish (`pl`).
  2. Verify all UI strings.
- **Expected Result:**
  - All 6 supported languages display correct translations from `Localizable.xcstrings` and `InfoPlist.xcstrings`.
  - Russian language is strictly excluded.

---

### `[TC-LOC-003]` Haptic Feedback Contextual Triggering
- **Type / Priority:** `Regression`
- **Preconditions:** Physical iPhone device (Haptics enabled in Settings).
- **Steps:**
  1. Tap play/pause on a torrent.
  2. Swipe and tap delete.
  3. Successfully add a new torrent.
- **Expected Result:**
  - Distinct tactile responses fire via `HapticManager`:
    - Selection/impact on play/pause and swipe.
    - Success notification haptic on adding torrent or completing tip purchase.

---

### `[TC-LOC-004]` Dynamic Type Accessibility Scaling
- **Type / Priority:** `Regression`
- **Preconditions:** iOS Settings -> Accessibility -> Larger Text enabled.
- **Steps:**
  1. Increase Dynamic Type to maximum standard or accessibility size.
  2. View `TorrentRowView` and `SpeedIndicatorView`.
- **Expected Result:**
  - Text scales legibly.
  - Torrent name wraps gracefully; speed indicators do not clip or overlap navigation elements.

---

## 9. Lifecycle, Concurrency & Battery (`TC-PWR`)

### `[TC-PWR-001]` Background Polling Suspension (Zero Battery Drain)
- **Type / Priority:** `Smoke`
- **Preconditions:** Active server polling every 2–3s in `TorrentListView`.
- **Steps:**
  1. Send app to background (swipe up to Home or lock screen).
  2. Monitor network traffic / console logs.
- **Expected Result:**
  - `ScenePhase.background` immediately cancels polling `Task`.
  - Zero HTTP/RPC requests sent to Transmission daemon while suspended.

---

### `[TC-PWR-002]` Foreground Polling Resume
- **Type / Priority:** `Smoke`
- **Preconditions:** App suspended in background.
- **Steps:**
  1. Bring Loza back to foreground (`ScenePhase.active`).
- **Expected Result:**
  - Polling task restarts immediately.
  - Fresh server stats and torrent list are displayed without requiring manual pull-to-refresh.

---

### `[TC-PWR-003]` Transparent CSRF 409 Session Handshake
- **Type / Priority:** `Regression`
- **Preconditions:** Transmission daemon restarted or session expired.
- **Steps:**
  1. Trigger any RPC request (e.g. pull to refresh).
  2. Transmission returns HTTP 409 Conflict with `X-Transmission-Session-Id` header.
- **Expected Result:**
  - `TransmissionInterceptor` intercepts 409 status code.
  - Thread-safe storage captures new session ID.
  - Interceptor retries request transparently.
  - User sees no error or disconnection alert.

---

## 10. Automated Screenshots & App Store Connect Upload (`TC-SCR`)

### `[TC-SCR-001]` Automated App Store Screenshot Capture
- **Type / Priority:** `Smoke`
- **Preconditions:**
  - Xcode and Fastlane environment configured.
  - Simulators configured on iOS 27.2: `iPhone 18 Pro Max` and `iPad Pro 13-inch (M5)`.
  - App launched with `--uitesting-mock` launch argument via `LozaSnapshotUITests` under `LozaUITests` scheme.
- **Steps:**
  1. Run `fastlane screenshots` (or `bundle exec fastlane screenshots`).
  2. Snapshot launches `LozaSnapshotUITests` with status bar override enabled (`override_status_bar(true)`).
  3. UI test navigates and captures 4 sequential screenshots:
     - `01_TorrentList`: Main torrent list populated with mock legal torrents.
     - `02_ServerList`: Server Management sheet accessed via `serverMenuButton` -> `manageServersButton`.
     - `03_TorrentFilter`: Filter and sorting options popover accessed via `filterButton`.
     - `04_TorrentDetail`: Torrent detail view accessed by tapping `Alpine-standard-3.20.3-x86_64.iso`.
  4. Snapshot executes the suite across 2 device configurations (`iPhone 18 Pro Max`, `iPad Pro 13-inch (M5)`) and 6 localized languages (`en-US`, `uk`, `de-DE`, `fr-FR`, `es-ES`, `pl`).
- **Expected Result:**
  - Fastlane snapshot captures exactly 4 screenshots per device per language (48 total PNG files) saved to `./fastlane/screenshots/`.
  - Status bar displays clean 9:41 AM time, 100% battery, and full cellular/Wi-Fi signal bars across all captures.
  - Screenshots render in light mode without UI clipping, missing localized strings, or hierarchy timeouts.

---

### `[TC-SCR-002]` App Store Connect Screenshot Upload Lane
- **Type / Priority:** `Regression`
- **Preconditions:**
  - App Store Connect API Key configured via environment variables (`APP_STORE_CONNECT_API_KEY_KEY_ID`, `APP_STORE_CONNECT_API_KEY_ISSUER_ID`, `APP_STORE_CONNECT_API_KEY_KEY_FILEPATH` or `APP_STORE_CONNECT_API_KEY_KEY`) or `--api_key_path` option.
  - Screenshots previously generated and stored in `./fastlane/screenshots/`.
  - Target app configured in App Store Connect with bundle identifier `com.smnk.loza`.
- **Steps:**
  1. Execute `fastlane upload_screenshots` (or `bundle exec fastlane upload_screenshots`).
  2. Fastlane validates App Store Connect API key authentication.
  3. Deliver lane executes with `skip_binary_upload: true`, `skip_metadata: true`, `screenshots_path: "./fastlane/screenshots"`, and `overwrite_screenshots: true`.
  4. Verify terminal output logs and App Store Connect dashboard for uploaded screenshot sets.
- **Expected Result:**
  - Screenshots are uploaded cleanly for each supported device display size (6.9" / 6.7" iPhone and 13" iPad) across all 6 localized languages (`en-US`, `uk`, `de-DE`, `fr-FR`, `es-ES`, `pl`).
  - Existing screenshots in App Store Connect are replaced accurately without dimensions or color space rejection errors.
  - Zero binary or metadata changes occur during the upload lane execution.
