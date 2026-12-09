# BTF RGB+CCT strip and Shelly Pro RGBWW PM — December 9, 2026

Wes supplied two photographs and requested a wiring diagram using the pictured components. This is a component connection reference only; no circuit schedule, website, purchase or live installation/configuration changes are requested.

## Intake and manufacturer verification

- Manual cover: BTF-LIGHTING `5050SMD RGBCCT`, 5 colors in 1, manual identifier `5050SMD-RGBCCT-5in1-02-ML`. Source: `C:\Codex\Wiki Files\.codex-attachments\5e9e9316-e346-4c36-b18b-ab8f0533fbfa\67ac45ff-c48a-4019-a193-aa3fdd87faef\1000008391.jpg`.
- Controller carton: Shelly Pro RGBWW PM, five-channel. Source: `C:\Codex\Wiki Files\.codex-attachments\5e9e9316-e346-4c36-b18b-ab8f0533fbfa\38869726-d894-4e0b-83cc-f5bf09e4ec3e\1000008392.jpg`.
- Manufacturer references checked December 9: [Shelly terminal legend and RGB+CCT wiring](https://kb.shelly.cloud/knowledge-base/shelly-pro-rgbww-pm), [BTF analog RGB+CCT family](https://www.btf-lighting.com/collections/5050-rgbcct-5in1-led-strip).

The connection uses RGB and CCT profile: O1 to R, O2 to G, O3 to B, O4 to WW, O5 to CW. The regulated constant-voltage supply's positive feeds both controller + and strip common +. Its negative feeds controller GND. Follow printed terminal names, not assumed physical pad order or lead colors. All five PWM channels are occupied by this strip; no separate load relay is inherently needed.

Wes subsequently confirmed that the pictured strips are **24 V** and requested separate 24 V and 12 V diagrams. The 24 V sheet uses his confirmed strip with a 24 V supply. The 12 V sheet is a separate example requiring a 12 V-rated strip; it is not an alternative supply arrangement for the pictured 24 V strip. LED density, wattage and length remain unconfirmed. Check each output against 6 A and total against 16 A. Supply wattage, wiring and protection require actual loads and cable lengths. Never parallel outputs. AC feed, protective earth and enclosure/protection details remain for qualified installation review. Do not place an AC wall dimmer ahead of this supply. The older single-channel house-zone output allocation must not be applied unchanged to an RGB+CCT strip; the workbook has not been revised by this request.

## Deliverables and QA

Printable landscape-letter PDF and inline PNG are outside Wiki Git:

- `C:\Users\wesbr\.codex\visualizations\2026\10\16\01a14585-ffe6-7850-8db1-efcdd58e7071\rgbcct-wiring-20261209\BTF-RGBCCT-Shelly-Pro-RGBWW-PM-Wiring.pdf`
- Same folder and basename with `.png` extension.

The one-page PDF was rendered at 2x and visually inspected for complete labels, shared-positive junction, all five output paths, layout and source links. Independent manufacturer review verified the mapping and topology. The drawing is functional rather than a physical terminal-placement template. No optional manual switches are shown because only the two photographed components were requested; a matching DC supply and appropriately sized protection are also shown as required system elements.

The voltage-specific update supersedes the original generic sheet. The same external folder now contains `BTF-RGBCCT-Shelly-Pro-RGBWW-PM-24V-Wiring.pdf` and `BTF-RGBCCT-Shelly-Pro-RGBWW-PM-12V-Wiring.pdf`, each with a corresponding PNG. The combined `BTF-RGBCCT-Shelly-Pro-RGBWW-PM-24V-and-12V-Wiring.pdf` contains the 24 V diagram on page 1 and 12 V diagram on page 2. Each rendered page was visually checked, and the combined PDF's page count and respective voltage text were verified. Existing source mappings, controller limits and pending load/protection sizing are preserved.

## Pondster reference publication

Wes then explicitly asked to record the **12 V** diagram on `pondstr.com`. The new nested Belong reference is `rgbcct-wiring`, inside `My LED-strip diagrams and controls`. Its shared registry supplies the preview, PDF link, typed guide and natural-voice startup facts. Explicit BTF/RGB+CCT/5-in-1 wiring requests and 12 V wiring requests reveal this section; a group-specific request still reveals the current source review. The old byte-preserved BLU/native single-channel PDF remains available separately. A 24 V wiring request is not presented as a match to this 12 V reference. No source workbook, group allocations, home automation or access policy changes are included.

The Site assets are `/documents/rgbcct-12v-wiring-20261209.pdf` (SHA-256 `2de00968923bd170239114994e92cbfee79936c476d59b7011c62805036db020`) and corresponding `.png` (SHA-256 `7638358e681ca1d3f7cc3ac42fbda57e9adb10ab687addd17ce219dd4ff3f84f`). Copies match the separate generated 12 V deliverables. Focused LED-reference/disclosure checks, TypeScript and production build passed. Local browser inspection confirmed both collapsible levels, new diagram image and correct PDF links. Live-source services were unavailable in the local preview, and no paid voice session was started. The owned local preview and server were closed.

Version **108** is live at `https://pondstr.com/#belong`. Site source: `732e3c2b39ad7ee31d25c594a297db12c4334782`; saved version: `appgprj_6ad4d98e08708191858cab113814704e~appgver_2f6983d1abd88191a118d0f6cce5652c`; deployment: `appgdep_6b1961745764819188da5b770fc5d930`, succeeded `2026-12-09T14:11:09.761534+00:00`, environment revision 5. Archive hash: `sha256:b124e63ccc7c1e07f47ed1f987818d7864de132633fd7445e40903f2c1845daf`.

The public PDF and PNG both returned 200 and matched the recorded hashes exactly. On the refreshed live site, typing “Show the 12 volt wiring diagram” in Pondster opened Belong and expanded both the parent LED-diagram section and precise RGB+CCT reference. Correct PDF links and 12 V versus 24 V context were visible. No microphone or paid natural conversation was used. The existing public tab is left on the expanded reference with voice off. Public access, D1/runtime bindings and both hourly automations remain unchanged. Site source is published; scoped Admin Wiki notes and source-text mirrors are committed locally without a Wiki push.

## Previously researched DIN rail link

At Wes's request, the earlier product URL was recovered from Jean's saved November 25 assistant message: [DigiKey — American Electrical TS3575SL](https://www.digikey.com/en/products/detail/american-electrical-inc/TS3575SL/382574). The old message described a 35 × 7.5 mm slotted top-hat rail, pre-cut six inches. Current listing access failed during the December 9 recheck, so the link was returned as historical research with length/pack quantity explicitly unverified. No order was placed. Other prior rail product URLs were not found in the bounded project/chat-source searches.
