# Design videos stay inline — December 2, 2026

Wes reported that Design opens with the Living Room film and that scrolling toward other room cards lets the video take over the screen. He requested keeping videos from maximizing on this page so visitors can reach the other galleries.

The shared `ScrollVideo` component expanded itself whenever its shell crossed viewport thresholds, listening to page scroll and resize. All three uses are on Design: Living Room, Garage Barn Door and Home Theatre. The automatic measurement/listener effect and its unused dismissal flag were removed. Videos now stay in their normal gallery frame while scrolling. Deliberate enlargement/restoration commands, ordinary native video controls, Escape/focus dismissal and inline gallery/voice controls remain available. The otherwise-unused fallback hint now points to Back to my gallery instead of suggesting scrolling out of an intentionally enlarged view.

Existing gallery-scroll, gallery-media-controls and Pondster site-controls suites passed. TypeScript, credential/private-reference scan, whitespace checks and supported Site build passed. Browser preview confirmed the Living Room film remains inline while scrolling until all lower room buttons are visible; clicking Master Bath directly then opens its gallery without a video overlay or keyboard workaround. No production vote/comment, paid voice session or real-device action was used for verification.

Version **101** is published at `https://pondstr.com/#design`. Pushed Site source: `7451fd45c31767b7a53eef2332d63ce7551e4d03`; saved version: `appgprj_6ad4d98e08708191858cab113814704e~appgver_ebe1dc1e1c3081918ec9105a87b680da`; deployment: `appgdep_6b101d45023c8191a1ad9663f7940264`; succeeded `2026-12-02T13:29:58.104212+00:00`, environment revision 5. Archive hash: `sha256:9e462f5c2413addbbca83b2ddc1b65acd7f311f9b7b74a19a4a530f5802768e1`.

Live browser review repeated the original path: default Living Room, scroll until the lower room cards are visible, then directly click Master Bath. The film stayed inline and the requested room opened without a takeover. Playback, gallery controls and current images remain. The public audience, data bindings and linked automations are preserved. The owned local preview was stopped after verification.

The change is one Site component. Its implementation text is mirrored under `site/gallery-source`; unrelated Project Room edits remain outside scope. Admin Wiki notes and mirror are committed locally; no Admin Wiki push is included in this request.
