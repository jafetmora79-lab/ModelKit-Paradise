# ModelKit Paradise | New retail boxes

Build the new kit's packaging to match the existing numbered retail collection. Work outside the game tree for the first proof. Keep the current branch and its newer features. This package contains references from main ae96349, an offline compositor reconstructed from the printed faces and a copy of the game's thumbnail script. Never apply an old patch or copy this folder wholesale into Godot.

## Start here

Open these three images at full resolution. Match Eclipse for Seraph and Ronin. Use the same layout for Inferno with art direction informed by Rex and the Lion. Lion has a unique illustrated pilot layout. Preserve its existing art and use the standard collection grid for new releases.

![Eclipse lid](references/eclipse/cover.jpg)
![Eclipse long side](references/eclipse/side.jpg)
![Eclipse short end](references/eclipse/end.jpg)

| As sold | As sold | As sold |
|---|---|---|
| ![Eclipse](references/eclipse/eclipse.webp) | ![Rex](references/rex/rex.webp) | ![Lion](references/lion/lion.webp) |

Each folder in references contains the unmodified three printed panels and a transparent product thumbnail. See examples/box000.jpg for the sealed box, lid049.jpg for an opened one and van045.jpg for the delivery screen.

## Get the product right first

1. Read the active game's kit ID, current display title, series, actual numbered playable part count, and final closed lid dimensions. Check the live KitPlan.meta value. Never infer the count from mesh nodes or old docs. Choose the next free three-digit catalogue number after checking other new work. Suggested only if available — 021 Seraph, 022 Ronin, 023 Inferno.
2. Use the real assembled model with its production albedo, clean antialiasing, soft directional light and a soft rim. Render a tight transparent PNG, ideally 2400 px or more on the long edge. No base, UI, baked text, old box, halo or radial burst. Keep the pose recognizable from a distance. Check horns, wings, feet and weapons against the actual asset. A transparent box thumbnail is never a model input.
3. Supply one text-free landscape background with a clear centre and enough bleed to crop vertically or horizontally. Reuse an appropriate licensed game backdrop to save credits. Aim for a painted 1990s hobby catalogue, atmospheric depth, restrained detail under the silhouette, and a strong light direction matching the render. Avoid copyrighted characters or third-party marks.

| Kit | Suggested direction |
|---|---|
| Seraph | Dawn above a floating city, pearl clouds and deep blue sky. Three-quarter front pose, wings visible against darker sky. |
| Ronin | Indigo mountain pass at sunset, distant lanterns and drifting maple leaves. Keep the helmet and blade clear of the badge. |
| Inferno | Basalt ridges, low volcanic glow and cool smoke. Showcase the complete long, wingless dragon in a readable side curve. Match the supplied model's colours. |

## Make a proof

Run Python 3 with Pillow 10 or newer. Install Pillow if missing. Run panels.py from this extracted folder. The following is a syntax example. Replace all sample metadata, including the count and dimensions, with verified values before production.

```sh
python panels.py --kit seraph --title "Seraph" --series "Neural Frame Series" --number 21 --parts 33 --outer 18.36 9.20 12.96 --scene dawn.jpg --model seraph.png --output proof01
```

The destination proof01/seraph/retail must be new. Use proof02 for another pass. The script composites supplied artwork and typesets the panels. It does not create the hero or the scenery. It reuses the Eclipse logo fragments, approximates the type metrics and expects manually reviewed art direction. Run the first kit only and show all three flat faces plus a three-quarter proof before batching.

- Cover 1420 × 1000. Upper left cream MKP tab, upper right three-digit navy badge, lower left series strip, vermilion rule, bold italic navy name on cream, double slash and parts / snap fit block. Keep important features clear of the corners and bottom 19 percent.
- Long side 1024 px wide. Darkened landscape behind the full-colour assembled model. Short end 820 px wide with full-colour landscape. Heights are proportional to the physical box. The example produces 513 and 582 px. Use BoxArt.outer(id) or measured closed lid W H D. Do not resize the physical box to fit the print.
- Use the bundled Rajdhani Bold and IBM Plex Mono Medium with their included licences. Match cream #FEF2DA, ink #111E37 and vermilion #DF3926. Check title width, contrast, spelling, series and count at 100 percent. If a wing or horn crosses the branding, adjust model fit or offset in the offline compositor. Keep its proportions.

## Install on the current game branch

1. Copy only cover.jpg, side.jpg and end.jpg to assets/kits/<id>/retail/. Let Godot import them. Follow existing import settings. Preserve old kits, manuals, physical packaging, inventory and saves.
2. Check scripts/retail_package.gd, RetailPackage.make_art. On ae96349 the PRINT_COUNTS dictionary must contain the exact ID and count matching meta.parts. All three textures must load or the procedural legacy cover returns. Add only the new entries. Keep the count guard. Check scripts/box_art.gd for storage dimensions and use the actual packed dimensions. Restart the game to clear cached BoxArt.
3. Use the repository's current tools/box_thumbs/render_box_thumbs.gd from the Godot project root with a graphical renderer. The copy in examples is for reference. Substitute the actual kit ID and an absolute output directory outside the project.

```sh
godot --path . --rendering-method gl_compatibility --resolution 640x480 -s tools/box_thumbs/render_box_thumbs.gd -- "/absolute/path/to/proofs" seraph
```

4. Verify the WebP has a transparent background, soft shadow, upright readable title and all corners in frame. Copy it to assets/ui/box_thumbs/<id>.webp and reimport. Check the actual order screen uses this thumbnail. Check any separate shop art path before claiming the shop is updated.
5. On a disposable save, show the sealed workbench box, shelf, delivery screen and lid removed. Confirm that the count matches the game, the lid opens, X-cut works and all faces are upright. Report what you actually verified. Do not push or merge without approval.
