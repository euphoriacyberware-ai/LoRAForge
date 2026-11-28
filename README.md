# LoRAForge

A native macOS application for generating, curating, and captioning character-LoRA training datasets.

![LoRAForge hero screenshot](screenshots/loraforge_v0.2.png)

## Overview

LoRAForge takes a character dataset from prompt to export in a single app. It connects to a [Draw Things](https://drawthings.ai) server for image generation and, optionally, to a vision model for automatic captioning through [Ollama](https://ollama.com) or any OpenAI-compatible server.

You write prompts, generate images, rank them down to one final per entry, caption each final with structured tags or free text, check tag coverage across the set, and export image + caption (`.txt`) pairs ready for LoRA training.

Projects are `.loraforge` bundles in a managed library. They save automatically, and generation results go to the project that requested them, even if you have since switched to another one.

**[Read the User Guide](USER_GUIDE.md)** for how everything works.

## Features

### Generate

- **Draw Things integration** — Generate through the Draw Things gRPC server, with saved connection profiles, TLS, shared secret, and auto-connect on launch
- **Visual configuration editor** — Choose model, sampler, steps, CFG, shift, LoRAs, and refiner from a form, with aspect ratio, orientation, and megapixel controls for image size; or edit the configuration JSON directly with validation
- **Configuration presets** — Keep named configurations in a library, and set them per project or per entry
- **Reference images** — Attach up to six reference images to an entry; they are sent as Draw Things moodboard images
- **Project macros** — Define a prompt snippet once and reference it as `<Name>` in any entry
- **Prompt templates** — Save a project's entry names and prompts, reuse them in other projects, and share them as JSON files
- **Queue manager** — Live preview and progress, pause and resume, and cancellation of waiting jobs

### Curate

- **Four-tier ranking** — Final, shortlist, candidate, and discarded, with one final image per entry
- **Image Viewer** — A separate window with zoom, keyboard navigation, and ranking, which updates as new images arrive
- **Image inspector** — See the prompt, seed, model, and LoRAs behind any generated image, recall those settings, or clone them into a new entry
- **Bring your own images** — Add images to an entry, or import a folder of images and caption files as new entries

### Caption

- **Structured tagging** — A category-based tag library shared by all projects, with captions rendered automatically from your tags
- **Manual and automatic captioning** — Write captions by hand, or auto-caption with Ollama or an OpenAI-compatible server such as Local Code or LM Studio
- **Caption locking and drift** — Lock a caption to freeze its text, and see when its tags would now render differently
- **Bulk actions** — Change tags, generation settings, or ranks across every entry at once
- **Krea 2 captioning instructions** — [Ready-made instructions](CaptionInstructions) for three caption styles

### Check and export

- **Dataset auditing** — Tag coverage and frequency by category, plus highlighting of entries that are missing a category
- **Dataset export** — Numbered image + caption (`.txt`) pairs, with finals only, finals and shortlist, or all kept images

### Organise

- **Project library** — Group projects into sidebar folders, duplicate them, and move the library wherever you like
- **Import** — Bring in `.loraforge` projects, along with their tags, and legacy v1 (`.lforge`) projects

## Screenshots

| Dataset Builder | Caption Editor |
|:---:|:---:|
| ![Dataset Builder](screenshots/dataset-builder.png) *Dataset Builder — generate, rank, and curate images* | ![Caption Editor](screenshots/caption-editor.png) *Caption Editor — structured tagging with live preview* |

| Tag Library | Reference Library |
|:---:|:---:|
| ![Tag Library](screenshots/tag-library.png) *Tag Library — manage categories and tags across all projects* | ![Reference Library](screenshots/reference-library.png) *References — organise source images for generation* |

| Tag Audit |
|:---:|
| ![Tag Audit](screenshots/caption-tag-audit.png) *Tag Audit — see tag coverage across categories before training* |

<!-- Uncomment each row once its screenshots exist (see screenshots/SHOTLIST.md).

| Generation settings | Image Viewer |
|:---:|:---:|
| ![Generation settings](screenshots/generation-editor-configuration.png) *Visual configuration editor* | ![Image Viewer](screenshots/image-viewer.png) *Image Viewer — review and rank at full size* |

| Bulk tag editor | Macros |
|:---:|:---:|
| ![Bulk tag editor](screenshots/bulk-tag-editor.png) *Bulk tag editor — change tags across a whole project* | ![Macros](screenshots/macros.png) *Macros — reusable prompt snippets* |

-->

## Requirements

- macOS 15.6 or later
- [Draw Things](https://drawthings.ai) with its gRPC API server enabled, for image generation
- Optional, for automatic captioning: a vision model served by [Ollama](https://ollama.com) or an OpenAI-compatible server

You can import, caption, audit, and export existing images without either server.

## Getting started

### Install from DMG

1. Download **LoRAForge.dmg** from the [latest release](../../releases/latest).
2. Open the DMG and drag LoRAForge into the Applications folder.
3. Launch LoRAForge from Applications.

> Back up your data before upgrading. See [Your data and backups](USER_GUIDE.md#your-data-and-backups).

### Quick start

1. **Start the server** — In Draw Things, turn on the API server with the gRPC protocol. ([Details](USER_GUIDE.md#set-up-draw-things))
2. **Connect** — In LoRAForge, open **Connections** in the sidebar, check the address, and click **Connect**.
3. **Save a configuration** — In Draw Things, copy your generation configuration. In LoRAForge, open **Configurations**, create a preset, paste it in, and set it as the default.
4. **Create a project** — Click **+** in the sidebar toolbar.
5. **Add entries** — Click **New** in the Dataset Builder, then write a prompt in each entry's generation settings.
6. **Generate** — Use the red **Generate** button in the toolbar to fill every entry that has no final image.
7. **Rank** — Mark one image per entry as final.
8. **Caption** — Open each entry's Caption Editor and assign tags, write a caption, or auto-caption.
9. **Audit and export** — Check coverage with **Audit**, then click **Export**.

## Demo project

A complete example project is in the [`Example Project`](Example%20Project/) folder. Download **Demo Character - Tina.loraforge.zip**, unzip it, then use the **Import project** button in the sidebar toolbar.

It has 13 entries, each with a final image and a tagged caption, and importing it adds the tags it uses to your tag library. It shows the whole workflow:

1. One reference image was imported into References and attached to every entry, the equivalent of placing it on the moodboard in Draw Things.
2. A FLUX.2 [klein] 9B KV configuration was used for all entries.
3. Images were generated in batches, then ranked, discarding and regenerating until each entry had a suitable final.
4. Finals were captioned with structured tags in the Caption Editor. The editor suggests your most used tags, and you can search for tags or add new ones in each category.
5. The audit was used to check tag distribution and to find entries where a category had been missed.

## Building from source

You need Xcode with Swift 6.3 or later (Xcode 26.4 or later).

1. Clone this repository and open `LoRAForge.xcodeproj` in Xcode.
2. Let Swift Package Manager resolve dependencies.
3. In the target's **Signing & Capabilities** tab, select your own development team.
4. Build and run.

From the command line:

```bash
xcodebuild -scheme LoRAForge -destination 'platform=macOS' build
```

The app tests launch LoRAForge against your real app data, so [back it up](USER_GUIDE.md#your-data-and-backups) first:

```bash
xcodebuild -scheme LoRAForge -destination 'platform=macOS' test
```

```bash
swift test --package-path Packages/TaggingCore
```

The domain model and caption renderer live in the `TaggingCore` local package, which has no UI or persistence dependencies.

## Dependencies

- [DrawThings-Swift](https://github.com/euphoriacyberware-ai/DrawThings-Swift) — Draw Things gRPC client and generation queue
- [DTConfigEditorKit](https://github.com/euphoriacyberware-ai/DTConfigEditorKit) — Editor for Draw Things generation configurations

## Support Me

If LoRAForge is useful to you, you can support its development:

[![Buy Me A Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-donate-yellow?logo=buymeacoffee&logoColor=white)](https://buymeacoffee.com/euphoriacyberware)

## License

Copyright Euphoria Cyberware AI.

LoRAForge is source-available under the [PolyForm Shield License 1.0.0](LICENSE.md). You may use, modify, and distribute it for any purpose except providing a product that competes with LoRAForge. See [LICENSE.md](LICENSE.md) for the full terms.
