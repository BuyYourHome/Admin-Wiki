# BTF RGB+CCT strip and Shelly Pro RGBWW PM — December 9, 2026

Wes supplied two photographs and requested a wiring diagram using the pictured components. This is a component connection reference only; no circuit schedule, website, purchase or live installation/configuration changes are requested.

## Intake and manufacturer verification

- Manual cover: BTF-LIGHTING `5050SMD RGBCCT`, 5 colors in 1, manual identifier `5050SMD-RGBCCT-5in1-02-ML`. Source: `C:\Codex\Wiki Files\.codex-attachments\5e9e9316-e346-4c36-b18b-ab8f0533fbfa\67ac45ff-c48a-4019-a193-aa3fdd87faef\1000008391.jpg`.
- Controller carton: Shelly Pro RGBWW PM, five-channel. Source: `C:\Codex\Wiki Files\.codex-attachments\5e9e9316-e346-4c36-b18b-ab8f0533fbfa\38869726-d894-4e0b-83cc-f5bf09e4ec3e\1000008392.jpg`.
- Manufacturer references checked December 9: [Shelly terminal legend and RGB+CCT wiring](https://kb.shelly.cloud/knowledge-base/shelly-pro-rgbww-pm), [BTF analog RGB+CCT family](https://www.btf-lighting.com/collections/5050-rgbcct-5in1-led-strip).

The connection uses RGB and CCT profile: O1 to R, O2 to G, O3 to B, O4 to WW, O5 to CW. The regulated constant-voltage supply's positive feeds both controller + and strip common +. Its negative feeds controller GND. Follow printed terminal names, not assumed physical pad order or lead colors. All five PWM channels are occupied by this strip; no separate load relay is inherently needed.

The photographed generic manual does not establish strip voltage, LED density, wattage or length. Both 12 V and 24 V variants exist. Match the supply to the actual reel label; check each output against 6 A and total against 16 A. Supply wattage, wiring and protection require actual loads and cable lengths. Never parallel outputs. AC feed, protective earth and enclosure/protection details remain for qualified installation review. Do not place an AC wall dimmer ahead of this supply. The older single-channel house-zone output allocation must not be applied unchanged to an RGB+CCT strip; the workbook has not been revised by this request.

## Deliverables and QA

Printable landscape-letter PDF and inline PNG are outside Wiki Git:

- `C:\Users\wesbr\.codex\visualizations\2026\10\16\01a14585-ffe6-7850-8db1-efcdd58e7071\rgbcct-wiring-20261209\BTF-RGBCCT-Shelly-Pro-RGBWW-PM-Wiring.pdf`
- Same folder and basename with `.png` extension.

The one-page PDF was rendered at 2x and visually inspected for complete labels, shared-positive junction, all five output paths, layout and source links. Independent manufacturer review verified the mapping and topology. The drawing is functional rather than a physical terminal-placement template. No optional manual switches are shown because only the two photographed components were requested; a matching DC supply and appropriately sized protection are also shown as required system elements.
