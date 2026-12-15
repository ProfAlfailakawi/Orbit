# Automatic watch warning layout check

These screenshots document the dashboard's stale-watch warning in six iPhone Duo-style viewport sizes, in light and dark appearance (12 captures total).

| Viewport | Light | Dark |
| --- | --- | --- |
| Folded portrait, 382 × 580 | [Screenshot](382x580-light.webp) | [Screenshot](382x580-dark.webp) |
| Folded landscape, 594 × 368 | [Screenshot](594x368-light.webp) | [Screenshot](594x368-dark.webp) |
| Tabletop / half-open, 600 × 480 | [Screenshot](600x480-light.webp) | [Screenshot](600x480-dark.webp) |
| Tabletop / half-open, 669 × 520 | [Screenshot](669x520-light.webp) | [Screenshot](669x520-dark.webp) |
| Open portrait, 669 × 867 | [Screenshot](669x867-light.webp) | [Screenshot](669x867-dark.webp) |
| Open landscape / book, 951 × 585 | [Screenshot](951x585-light.webp) | [Screenshot](951x585-dark.webp) |

Checked with WebKit 27.2 using an iPhone `WKWebView` user agent, a Capacitor bridge stub, and synthetic demo records. All 12 captures showed the warning inside the viewport with no horizontal overflow or clipping. They are browser-emulation evidence, not captures from a physical iPhone Duo. No native iOS or Android source, permission, or bridge code changed in this work, so there is no new binary to submit to either store.
