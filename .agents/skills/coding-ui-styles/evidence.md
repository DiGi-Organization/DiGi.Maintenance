# Evidence: UI Styles and Themes

Incidents behind [Coding - UI Styles.md](../Coding%20-%20UI%20Styles.md), keyed by its section numbers.

## §6 Closed gaps
- 2026-12-31: the failed security check banner (`.digi-node-banner`) became red, and the left-bar warnings
  (`.digi-node-warning`) became panels of §1. The "Check the notes above the form." banner was removed (§4).
- 2027-01-02: Machines, Jobs, Limits, AI permissions, access tokens and the name form write their outcomes as banners
  (`DiGi.User.WebAPI.UI` `63df99a`, `f066a0c`). Removing a machine or setting the default one had failed without a word.
  The notification dialog keeps its text on purpose: it covers the banner (§4). The "access request page" that §6 also
  named was not found in any web repository; the card of an AI model's request (`createNodeApprovalCard`) answers in itself.
- 2027-01-02: the long line beside the progress of a paused run became the amber "!" (`37608ea`, §5). Opened inside the
  list, its words were cut off for the last row, hence `floatNodeHelp`.
