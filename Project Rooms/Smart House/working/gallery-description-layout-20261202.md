# Gallery descriptions and choice totals — December 2, 2026

Wes requested that every Design gallery's description beneath its title use the available screen/content width, reducing unnecessary vertical wrapping. He also requested moving the aggregate vote count down into the color-scheme section.

The shared gallery heading now stacks its title and description and uses the full gallery-content column. The previous 480-pixel description limit and side-by-side vote badge no longer constrain that text. A compact, wrapping choices header carries the aggregate total directly above the color selectors or ordinary design cards, after any featured gallery film. Empty galleries have no vote header. Existing room navigation, per-choice totals, vote actions, paired view selection, film behavior and source descriptions are preserved.

Preview verification covered Master Bath, Hall Bath and the empty Kitchen gallery, plus the Living Room film/choices order. The Master Bath description and gallery column both measured 768.5 pixels wide, with no total in the title header and exactly one aggregate total in the choices header. The compact header wraps on smaller widths. TypeScript, existing gallery-scroll and paired-design regressions, whitespace checks and the supported Site build passed. No production vote, paid voice call or new test data was used.

Version **103** is published at `https://pondstr.com/#design`. Site source: `163d3f2f2e7b8ec2255f67bd4acf44c7886cdfef`; saved version: `appgprj_6ad4d98e08708191858cab113814704e~appgver_f8293619ba7c81919a31a0e2d22eb185`; deployment: `appgdep_6b102e341e6c819187cc2c97341aa196`, succeeded `2026-12-02T14:42:05.519725+00:00`, environment revision 5. Archive SHA-256: `581f244724f7d0c07cd54de84d8b1218fbe0e26968d33e2e1edb1b85b5ffc500`.

Live verification confirmed the Living Room aggregate total follows its film, and Master Bath's 768.5-pixel description spans its entire 768.5-pixel gallery column. The live title header has no vote total; the color-scheme header carries the actual total. The existing public Site tab is refreshed and open on Master Bath. Temporary preview and server were closed. Public audience, database bindings and runtime settings remain unchanged.

Only Smart House notes and source-text mirrors are committed to Admin Wiki; unrelated local work is excluded, and no Admin Wiki push is part of this request.
