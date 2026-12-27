(** Offline Gruvbox Light & Dark theme CSS, toggle UI, and inline scripts for [mmwiki]. *)

(** Complete stylesheet with Gruvbox Light and Dark CSS custom properties,
    [prefers-color-scheme: dark] fallback, syntax-highlighting token colors,
    GitHub-style alerts, tables, and MathML styling. *)
val css : string

(** Pre-paint inline script for [<head>] that applies the saved
    [mmwiki-theme] preference (or OS dark-mode preference) before first paint. *)
val head_script : string

(** Accessible Light/Dark theme toggle button for the page header. *)
val toggle_button : string

(** Inline script placed before [</body>] wiring the theme toggle button and
    persisting changes to [localStorage]. *)
val toggle_script : string

(** Offline inline SVG icon for a GitHub-style alert kind
    (["note"], ["tip"], ["important"], ["warning"], or ["caution"]). *)
val alert_icon : string -> string
