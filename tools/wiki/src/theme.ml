open Core

let gruvbox_light_vars =
  {|color-scheme: light; --gb-bg0: #fbf1c7; --gb-bg1: #f2e5bc; --gb-bg2: #ebdbb2; --gb-bg3: #d5c4a1; --gb-fg1: #3c3836; --gb-fg2: #504945; --gb-gray: #7c6f64; --gb-orange: #af3a03; --gb-red: #9d0006; --gb-green: #79740e; --gb-yellow: #b57614; --gb-blue: #076678; --gb-purple: #8f3f71; --gb-aqua: #427b58; --bg: var(--gb-bg0); --fg: var(--gb-fg1); --fg-secondary: var(--gb-fg2); --muted: var(--gb-gray); --panel: var(--gb-bg1); --surface-alt: var(--gb-bg2); --border: var(--gb-bg3); --accent: var(--gb-blue); --accent-hover: var(--gb-orange); --code-bg: var(--gb-bg1); --table-stripe: rgba(235, 219, 178, 0.48); --table-hover: rgba(213, 196, 161, 0.45); --alert-note-bg: rgba(7, 102, 120, 0.09); --alert-tip-bg: rgba(121, 116, 14, 0.10); --alert-important-bg: rgba(143, 63, 113, 0.09); --alert-warning-bg: rgba(181, 118, 20, 0.11); --alert-caution-bg: rgba(157, 0, 6, 0.09); --hl-kw: var(--gb-red); --hl-ty: var(--gb-yellow); --hl-str: var(--gb-green); --hl-num: var(--gb-purple); --hl-com: var(--gb-gray); --hl-fn: var(--gb-blue); --hl-attr: var(--gb-aqua); --hl-add: var(--gb-green); --hl-add-bg: rgba(121, 116, 14, 0.15); --hl-del: var(--gb-red); --hl-del-bg: rgba(157, 0, 6, 0.13); --hl-hdr: var(--gb-orange);|}
;;

let gruvbox_dark_vars =
  {|color-scheme: dark; --gb-bg0: #282828; --gb-bg1: #3c3836; --gb-bg2: #504945; --gb-bg3: #665c54; --gb-fg1: #ebdbb2; --gb-fg2: #d5c4a1; --gb-gray: #a89984; --gb-orange: #fe8019; --gb-red: #fb4934; --gb-green: #b8bb26; --gb-yellow: #fabd2f; --gb-blue: #83a598; --gb-purple: #d3869b; --gb-aqua: #8ec07c; --bg: var(--gb-bg0); --fg: var(--gb-fg1); --fg-secondary: var(--gb-fg2); --muted: var(--gb-gray); --panel: var(--gb-bg1); --surface-alt: var(--gb-bg2); --border: var(--gb-bg3); --accent: var(--gb-blue); --accent-hover: var(--gb-orange); --code-bg: var(--gb-bg1); --table-stripe: rgba(60, 56, 54, 0.55); --table-hover: rgba(80, 73, 69, 0.65); --alert-note-bg: rgba(131, 165, 152, 0.14); --alert-tip-bg: rgba(184, 187, 38, 0.13); --alert-important-bg: rgba(211, 134, 155, 0.14); --alert-warning-bg: rgba(250, 189, 47, 0.14); --alert-caution-bg: rgba(251, 73, 52, 0.14); --hl-kw: var(--gb-red); --hl-ty: var(--gb-yellow); --hl-str: var(--gb-green); --hl-num: var(--gb-purple); --hl-com: var(--gb-gray); --hl-fn: var(--gb-blue); --hl-attr: var(--gb-aqua); --hl-add: var(--gb-green); --hl-add-bg: rgba(184, 187, 38, 0.16); --hl-del: var(--gb-red); --hl-del-bg: rgba(251, 73, 52, 0.16); --hl-hdr: var(--gb-orange);|}
;;

let css_body =
  {|
* { box-sizing: border-box; }
body { margin: 0; font-family: system-ui, -apple-system, sans-serif; background: var(--bg); color: var(--fg); line-height: 1.65; }
::selection { background: var(--gb-yellow); color: var(--gb-bg0); }
.skip-link { position: absolute; left: -999px; top: 0.5rem; z-index: 10; padding: 0.35rem 0.7rem; background: var(--panel); color: var(--fg); border: 1px solid var(--accent); border-radius: 4px; }
.skip-link:focus { left: 0.5rem; }
.layout { display: grid; grid-template-columns: 290px minmax(0, 1fr); min-height: 100vh; }
aside { background: var(--panel); border-right: 1px solid var(--border); padding: 1rem 0.85rem 1.5rem; overflow-y: auto; max-height: 100vh; position: sticky; top: 0; }
aside .brand { font-size: 1.02rem; font-weight: 700; margin: 0 0 0.75rem 0.35rem; color: var(--gb-orange); letter-spacing: -0.01em; }
aside .brand a { color: inherit; text-decoration: none; }
aside .brand a:hover { color: var(--accent); }
form.search { display: flex; gap: 0.35rem; margin-bottom: 0.75rem; }
main form.search { max-width: 32rem; margin: 0.75rem 0 1.25rem; }
input[type="search"] { flex: 1; min-width: 0; padding: 0.35rem 0.55rem; border: 1px solid var(--border); border-radius: 4px; background: var(--bg); color: var(--fg); font-size: 0.85rem; }
input[type="search"]::placeholder { color: var(--muted); }
input[type="search"]:focus { border-color: var(--accent); }
button, .nav-toggle-label { padding: 0.35rem 0.65rem; border: 1px solid var(--border); border-radius: 4px; background: var(--surface-alt); color: var(--fg); cursor: pointer; font-size: 0.85rem; font-family: inherit; }
button:hover, .nav-toggle-label:hover { background: var(--border); color: var(--fg); }
.nav-toggle, .nav-toggle-label { display: none; }
aside h2, aside summary { display: flex; align-items: center; gap: 0.4rem; font-size: 0.72rem; font-weight: 600; text-transform: uppercase; letter-spacing: 0.05em; color: var(--muted); margin: 1rem 0 0.3rem 0; padding: 0.15rem 0.35rem; }
aside .nav-section:first-child > h2 { margin-top: 0.25rem; }
aside summary { cursor: pointer; list-style: none; border-radius: 4px; }
aside summary::-webkit-details-marker { display: none; }
aside summary::after { content: "\25B8"; margin-left: auto; font-size: 0.8rem; transition: transform 0.15s; }
aside details[open] > summary::after { transform: rotate(90deg); }
aside summary:hover { color: var(--fg); background: var(--surface-alt); }
aside ul { list-style: none; margin: 0; padding: 0; }
aside ul.sub { margin: 0.1rem 0 0.25rem 0.75rem; padding-left: 0.45rem; border-left: 1px solid var(--border); }
aside li a { display: flex; align-items: baseline; gap: 0.5rem; padding: 0.2rem 0.4rem; border-radius: 4px; color: var(--fg-secondary); text-decoration: none; font-size: 0.86rem; }
aside li a .label { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
aside li a:hover { background: var(--surface-alt); color: var(--fg); }
aside li a.active { background: var(--surface-alt); color: var(--gb-orange); font-weight: 600; box-shadow: inset 2px 0 0 var(--gb-orange); }
aside a.folder .count::after { content: " \203A"; }
.count { color: var(--muted); font-size: 0.75rem; font-weight: 400; font-variant-numeric: tabular-nums; }
a:focus-visible, summary:focus-visible, button:focus-visible, input:focus-visible, .nav-toggle:focus-visible + .nav-toggle-label { outline: 2px solid var(--accent); outline-offset: 1px; }
main { padding: 1.5rem 2.5rem; max-width: 1080px; min-width: 0; overflow-wrap: break-word; }
h1, h2, h3, h4, h5, h6 { color: var(--fg); line-height: 1.3; margin-top: 1.5rem; margin-bottom: 0.65rem; }
h1 { font-size: 1.85rem; margin-top: 0.25rem; padding-bottom: 0.35rem; border-bottom: 2px solid var(--border); }
h2 { font-size: 1.4rem; padding-bottom: 0.2rem; border-bottom: 1px solid var(--surface-alt); }
h3 { font-size: 1.15rem; color: var(--fg-secondary); }
hr { border: 0; border-top: 1px solid var(--border); margin: 1.5rem 0; }
img { max-width: 100%; height: auto; border-radius: 4px; }
header.topbar { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 0.6rem 1rem; padding-bottom: 0.75rem; margin-bottom: 1.25rem; border-bottom: 1px solid var(--border); font-size: 0.85rem; color: var(--muted); }
header.topbar a { color: var(--accent); text-decoration: none; }
header.topbar a:hover { color: var(--accent-hover); text-decoration: underline; }
.topbar-actions { display: flex; flex-wrap: wrap; align-items: center; gap: 0.65rem; }
.topbar-links { display: inline-flex; flex-wrap: wrap; align-items: center; gap: 0.35rem; }
.theme-toggle { display: inline-flex; align-items: center; gap: 0.35rem; padding: 0.28rem 0.6rem; border: 1px solid var(--border); border-radius: 999px; background: var(--panel); color: var(--fg); font-size: 0.8rem; font-weight: 600; line-height: 1.2; transition: background 0.15s, border-color 0.15s, color 0.15s; }
.theme-toggle:hover { background: var(--surface-alt); border-color: var(--gb-orange); color: var(--gb-orange); }
.theme-icon { display: inline-flex; align-items: center; justify-content: center; }
.theme-icon-sun { display: none; }
.theme-icon-moon { display: inline-flex; }
[data-theme="dark"] .theme-icon-sun { display: inline-flex; }
[data-theme="dark"] .theme-icon-moon { display: none; }
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) .theme-icon-sun { display: inline-flex; }
  :root:not([data-theme="light"]) .theme-icon-moon { display: none; }
}
.crumbs { display: flex; flex-wrap: wrap; align-items: center; gap: 0.3rem; min-width: 0; overflow-wrap: anywhere; }
.crumbs .sep { color: var(--muted); opacity: 0.7; }
.crumbs [aria-current] { color: var(--fg); font-weight: 600; }
.meta { color: var(--muted); font-size: 0.9rem; }
ul.listing { list-style: none; margin: 0.25rem 0 1.25rem; padding: 0; border-top: 1px solid var(--border); }
ul.listing li { display: flex; align-items: baseline; gap: 0.75rem; padding: 0.42rem 0.4rem; border-bottom: 1px solid var(--border); }
ul.listing li:hover { background: var(--panel); }
ul.listing li a { flex: 1; min-width: 0; overflow-wrap: anywhere; text-decoration: none; }
ul.listing li a:hover { text-decoration: underline; }
ul.listing .file { color: var(--muted); font-size: 0.8rem; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; overflow-wrap: anywhere; }
ul.search-results { list-style: none; margin: 0.75rem 0 1.5rem; padding: 0; display: grid; gap: 0.65rem; }
ul.search-results li { padding: 0.75rem 0.95rem; background: var(--panel); border: 1px solid var(--border); border-radius: 6px; }
ul.search-results li:hover { border-color: var(--gb-orange); }
ul.search-results li small { color: var(--muted); }
ul.search-results li code { display: inline-block; margin-top: 0.35rem; background: var(--bg); }
a { color: var(--accent); text-underline-offset: 2px; }
a:hover { color: var(--accent-hover); }
pre, code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; background: var(--code-bg); border-radius: 4px; }
code { padding: 0.12rem 0.34rem; font-size: 0.88em; border: 1px solid var(--surface-alt); color: var(--fg); }
pre { padding: 0.9rem; overflow-x: auto; line-height: 1.5; }
pre code { padding: 0; background: none; border: 0; font-size: 0.88em; }
pre.code-block { position: relative; border: 1px solid var(--border); border-radius: 6px; }
pre.code-block[data-lang] { padding-top: 1.65rem; }
pre.code-block[data-lang]::before { content: attr(data-lang); position: absolute; top: 0.3rem; right: 0.65rem; padding: 0.05rem 0.4rem; border-radius: 3px; background: var(--surface-alt); font-size: 0.68rem; font-weight: 600; text-transform: uppercase; letter-spacing: 0.05em; color: var(--muted); user-select: none; pointer-events: none; }
.hl-kw { color: var(--hl-kw); font-weight: 600; }
.hl-ty { color: var(--hl-ty); }
.hl-str { color: var(--hl-str); }
.hl-num { color: var(--hl-num); }
.hl-com { color: var(--hl-com); font-style: italic; }
.hl-fn { color: var(--hl-fn); }
.hl-attr { color: var(--hl-attr); }
.hl-add { color: var(--hl-add); background: var(--hl-add-bg); display: inline-block; width: 100%; }
.hl-del { color: var(--hl-del); background: var(--hl-del-bg); display: inline-block; width: 100%; }
.hl-hdr { color: var(--hl-hdr); font-weight: 600; }
.table-wrap { overflow-x: auto; margin: 1rem 0; max-width: 100%; border: 1px solid var(--border); border-radius: 6px; }
table { border-collapse: collapse; margin: 0; width: 100%; }
th, td { border: 1px solid var(--border); padding: 0.5rem 0.7rem; text-align: left; vertical-align: top; overflow-wrap: break-word; word-break: normal; min-width: 7.5rem; }
th { background: var(--panel); color: var(--fg); font-weight: 600; }
tr:nth-child(even) td { background: var(--table-stripe); }
tr:hover td { background: var(--table-hover); }
td code, th code { overflow-wrap: break-word; word-break: normal; }
math { font-size: 1.05em; color: var(--fg); }
math[display="block"] { margin: 1rem auto; overflow-x: auto; max-width: 100%; padding: 0.5rem 0.85rem; text-align: center; background: var(--panel); border: 1px solid var(--border); border-radius: 6px; }
blockquote { border-left: 4px solid var(--gb-orange); background: var(--panel); margin: 1rem 0; padding: 0.6rem 1rem; border-radius: 0 6px 6px 0; color: var(--fg-secondary); }
blockquote > :first-child { margin-top: 0; }
blockquote > :last-child { margin-bottom: 0; }
.markdown-alert { margin: 1rem 0; padding: 0.75rem 1rem; border-left: 4px solid var(--alert-accent); background: var(--alert-bg); border-radius: 0 6px 6px 0; color: var(--fg); }
.markdown-alert-title { display: flex; align-items: center; gap: 0.45rem; margin: 0 0 0.4rem 0; font-weight: 700; font-size: 0.92rem; color: var(--alert-accent); }
.markdown-alert-icon { display: inline-flex; align-items: center; flex-shrink: 0; }
.markdown-alert > :last-child { margin-bottom: 0; }
.markdown-alert-note { --alert-accent: var(--gb-blue); --alert-bg: var(--alert-note-bg); }
.markdown-alert-tip { --alert-accent: var(--gb-green); --alert-bg: var(--alert-tip-bg); }
.markdown-alert-important { --alert-accent: var(--gb-purple); --alert-bg: var(--alert-important-bg); }
.markdown-alert-warning { --alert-accent: var(--gb-yellow); --alert-bg: var(--alert-warning-bg); }
.markdown-alert-caution { --alert-accent: var(--gb-red); --alert-bg: var(--alert-caution-bg); }
@media (max-width: 820px) {
  .layout { grid-template-columns: minmax(0, 1fr); }
  aside { position: static; max-height: none; border-right: none; border-bottom: 1px solid var(--border); padding: 0.75rem; }
  .nav-toggle { display: block; position: absolute; width: 1px; height: 1px; opacity: 0; }
  .nav-toggle-label { display: flex; justify-content: space-between; align-items: center; }
  .sidebar-nav { display: none; }
  .nav-toggle:checked ~ .sidebar-nav { display: block; }
  main { padding: 1rem; }
  aside li a, aside summary { padding-block: 0.5rem; }
  aside li a .label { white-space: normal; overflow-wrap: anywhere; }
  ul.listing li { flex-wrap: wrap; gap: 0.1rem 0.75rem; }
}
|}
;;

let css =
  String.concat
    [ "\n:root, [data-theme=\"light\"] { "
    ; gruvbox_light_vars
    ; " }\n[data-theme=\"dark\"] { "
    ; gruvbox_dark_vars
    ; " }\n@media (prefers-color-scheme: dark) {\n  :root:not([data-theme=\"light\"]) { "
    ; gruvbox_dark_vars
    ; " }\n}"
    ; css_body
    ]
;;

let head_script =
  {|<script id="mmwiki-theme-init">(function(){try{var s=localStorage.getItem('mmwiki-theme');var t=(s==='dark'||s==='light')?s:(window.matchMedia&&window.matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light');document.documentElement.dataset.theme=t;}catch(e){}})();</script>|}
;;

let toggle_button =
  {|<button id="theme-toggle" class="theme-toggle" type="button" aria-pressed="false" aria-label="Switch to Gruvbox Dark theme" title="Toggle Gruvbox Light / Dark theme"><span class="theme-icon theme-icon-sun" aria-hidden="true"><svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/></svg></span><span class="theme-icon theme-icon-moon" aria-hidden="true"><svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/></svg></span><span class="theme-label">Dark</span></button>|}
;;

let toggle_script =
  {|<script id="mmwiki-theme-toggle">(function(){var btn=document.getElementById('theme-toggle');if(!btn)return;var label=btn.querySelector('.theme-label');var mq=window.matchMedia?window.matchMedia('(prefers-color-scheme: dark)'):null;function current(){var d=document.documentElement.dataset.theme;if(d==='dark'||d==='light')return d;return(mq&&mq.matches)?'dark':'light';}function sync(t){var isDark=(t==='dark');btn.setAttribute('aria-pressed',isDark?'true':'false');btn.setAttribute('aria-label',isDark?'Switch to Gruvbox Light theme':'Switch to Gruvbox Dark theme');if(label)label.textContent=isDark?'Light':'Dark';}sync(current());btn.addEventListener('click',function(){var next=(current()==='dark')?'light':'dark';document.documentElement.dataset.theme=next;try{localStorage.setItem('mmwiki-theme',next);}catch(e){}sync(next);});if(mq&&mq.addEventListener){mq.addEventListener('change',function(ev){try{if(localStorage.getItem('mmwiki-theme'))return;}catch(e){}var t=ev.matches?'dark':'light';document.documentElement.dataset.theme=t;sync(t);});}})();</script>|}
;;

let alert_icon = function
  | "note" ->
    {|<svg viewBox="0 0 16 16" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><circle cx="8" cy="8" r="6.5"/><path d="M8 7v4M8 4.8h.01"/></svg>|}
  | "tip" ->
    {|<svg viewBox="0 0 16 16" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M6 12.5h4M6.5 14.5h3M5.5 10.5c-.9-.9-1.5-2.1-1.5-3.5a4 4 0 1 1 8 0c0 1.4-.6 2.6-1.5 3.5-.3.3-.5.7-.5 1.2v.3H6v-.3c0-.5-.2-.9-.5-1.2z"/></svg>|}
  | "important" ->
    {|<svg viewBox="0 0 16 16" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M2.5 3.5h11v8h-6l-3 2.5v-2.5h-2zM8 5.5v2.8M8 10h.01"/></svg>|}
  | "warning" ->
    {|<svg viewBox="0 0 16 16" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M8 2.2 14.2 13H1.8zM8 6.2v3.3M8 11.4h.01"/></svg>|}
  | "caution" ->
    {|<svg viewBox="0 0 16 16" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><polygon points="5.3,1.8 10.7,1.8 14.2,5.3 14.2,10.7 10.7,14.2 5.3,14.2 1.8,10.7 1.8,5.3"/><path d="M8 5.2v3.6M8 10.9h.01"/></svg>|}
  | _ -> ""
;;
