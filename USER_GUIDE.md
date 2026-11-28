# LoRAForge User Guide

[← Back to the README](README.md)

## Contents

- [How LoRAForge is organised](#how-loraforge-is-organised)
- [Set up Draw Things](#set-up-draw-things)
- [Connections](#connections)
- [Projects and the library](#projects-and-the-library)
- [Generation configurations](#generation-configurations)
- [Reference images](#reference-images)
- [Entries and prompts](#entries-and-prompts)
- [Macros](#macros)
- [Prompt templates](#prompt-templates)
- [Generating images](#generating-images)
- [Reviewing and ranking](#reviewing-and-ranking)
- [Using existing images](#using-existing-images)
- [The tag library](#the-tag-library)
- [Captioning](#captioning)
- [Bulk actions](#bulk-actions)
- [Checking coverage](#checking-coverage)
- [Exporting](#exporting)
- [Your data and backups](#your-data-and-backups)

## How LoRAForge is organised

| Term | Meaning |
|---|---|
| **Project** | One dataset, stored as a `.loraforge` bundle in the library. |
| **Entry** | One item in the dataset: a prompt and its settings, the images made from it, and a caption. |
| **Final image** | The one image chosen to represent an entry. Only entries with a final image are exported. |
| **Tag library** | Categories and tags shared by every project. |

The sidebar has three sections:

- **Projects** — your datasets, optionally grouped into folders
- **Libraries** — **Tags**, **Configurations**, and **Templates**, shared by all projects
- **Settings** — **General** and **Connections**

When a project is selected, the tabs at the top of the window switch between **Dataset Builder**, **References**, **Macros**, and **Settings** for that project.

There is no save command. LoRAForge saves your changes automatically.

## Set up Draw Things

LoRAForge generates images through the Draw Things API server. In Draw Things, open the **Advanced** panel, find **API Server**, choose the **gRPC** protocol, and turn on **Server Online**.

![Draw Things API Server](screenshots/drawthings-api-server.png)

| Draw Things setting | In LoRAForge |
|---|---|
| Port (7859 by default) and IP | Include them in the **Address** field |
| Transport Layer Security | Turn **Use TLS** on or off to match |
| Shared Secret | Enter the same value in **Shared secret** |
| Response Compression | Works either way; there is nothing to set |
| Enable Model Browsing | Recommended. Lets LoRAForge offer your installed models and LoRAs in menus |
| Bridge Mode | Enable it to use DT+ features |

To connect from another Mac, set the Draw Things **IP** option to something other than localhost only.

## Connections

Open **Connections** in the sidebar. The left side configures Draw Things; the right side configures captioning.

![Connection settings](screenshots/connection-settings.png)

### Draw Things

- **Active connection** — Set the address (`localhost:7859` by default), TLS, and shared secret, then click **Connect**. The bolt button in the toolbar connects and disconnects from anywhere in the app, and turns green when connected.
- **Profiles** — **Save current as profile** keeps the active settings under a name. Click **Connect** beside a profile to switch to it. Right-click a profile to edit, delete, or set it as the default.
- **Server models** — Shows how many models, LoRAs, and ControlNets the server reports, when model browsing is enabled.
- **Startup** — **Auto-connect on launch** connects to the default profile when LoRAForge starts.

Switching profiles while jobs are queued asks for confirmation, because the queued jobs are discarded.

### Captioning profiles

A captioning profile says where to send an image, which model to use, and what to ask it. Click **Add profile**.

| Field | Ollama | OpenAI-compatible |
|---|---|---|
| Endpoint | `http://localhost:11434` | `http://127.0.0.1:11435/v1` (include `/v1`) |
| Model | Required | Optional. Local Code ignores it and uses the model selected in the app |
| Turn off reasoning | — | On by default. Reasoning models are much faster with it on, and may run out of tokens before answering with it off |
| Instruction | Sent with every image | Sent with every image, as the system message |

Choose **OpenAI-compatible** for Local Code, LM Studio, and similar servers. Images sent to these servers are scaled to at most 1024 pixels on the long side.

If the instruction contains `{trigger}`, it is replaced with the entry's **Subject** tag. Assign a Subject tag before captioning with such a profile.

#### Krea 2 instructions

The [`CaptionInstructions`](CaptionInstructions) folder has instructions for captioning character datasets for Krea 2. Paste one file's contents into a profile's **Instruction** field.

| File | Caption style |
|---|---|
| [`krea2-slots.md`](CaptionInstructions/krea2-slots.md) | One comma-separated line, 15–30 words |
| [`krea2-short.md`](CaptionInstructions/krea2-short.md) | The trigger and one or two sentences, 25–45 words |
| [`krea2-long.md`](CaptionInstructions/krea2-long.md) | The trigger and three to five sentences, 70–120 words |

All three use `{trigger}` and leave out constant identity traits. They are for datasets of adult characters only. If the model replies `SKIPPED: subject may be a minor`, that reply is saved as the entry's caption, so review captions before exporting.

<!-- Uncomment once captured: ![Captioning profile editor](screenshots/captioning-profile.png) -->

## Projects and the library

The buttons at the top of the sidebar are **Import project**, **New folder**, and **New project**.

- **Folders** — Drag a project onto a folder, or right-click it and choose **Move to**. Drag it onto the **Projects** heading to move it out. Folders are one level deep.
- **Project actions** — Right-click a project to move, rename, duplicate, or delete it.
- **Folder actions** — Right-click a folder to create a project in it, rename it, or delete it. When deleting a folder that has projects, choose **Ungroup projects** to keep them, or delete them along with the folder.

Deleting a project permanently deletes its images.

<!-- Uncomment once captured: ![Sidebar with project folders](screenshots/sidebar-folders.png) -->

### Importing projects

**Import project** accepts `.loraforge` and `.lforge` projects, or a folder containing them. Only the top level of a chosen folder is searched.

- **`.loraforge`** — The project is copied into your library. Categories and tags you don't have are added to your tag library, and matching ones are reused.
- **`.lforge`** (version 1) — Each prompt becomes an entry, with its images, ranks, source images, and configuration. A final image's caption becomes a manual caption.

A project whose name is already in your library is not imported.

### General settings

**General** shows the library location and project count. **Reveal in Finder** opens the folder, and **Change location** moves your projects and folders to a new one. Anything already at the destination with the same name is left where it is.

![General settings](screenshots/general-settings.png)

## Generation configurations

A generation configuration is the Draw Things settings used to make an image. It can be set in three places:

1. **Configurations library** — named presets you can reuse
2. **Project default** — in the project's **Settings** tab; new entries start with a copy
3. **Entry** — in the entry's generation settings

Loading a preset or inheriting a default **copies** it. Later changes to the preset or default don't affect existing entries.

Seed and batch size are controlled by LoRAForge, so those values in a configuration are ignored. Each job makes one image.

### Copying a configuration from Draw Things

In Draw Things, open your model settings, tap the `···` menu, and choose **Copy Configuration**.

![Copy Configuration in Draw Things](screenshots/drawthings-configurations.png)

In LoRAForge, open **Configurations**, type a name, click **+**, then use **Paste JSON** in the editor.

Right-click a preset to set it as the default, rename, duplicate, or delete it. New projects start with the preset you set as default.

![Configuration library](screenshots/configuration-library.png)

### The configuration editors

Project settings and entry settings both have two tabs that edit the same configuration.

**Configuration** is a form:

| Section | Settings |
|---|---|
| Model | Model, sampler, steps, CFG |
| Size | Aspect ratio (1:1, 5:4, 4:3, 3:2, 16:9, 2:1), portrait/landscape switch, 1–4 megapixel presets, width, height |
| Shift | Resolution dependent shift, shift |
| LoRAs | Add or remove LoRAs and set each weight |
| Refiner | Refiner model and the point where it takes over |
| Color | Color calibration |

Picking an aspect ratio keeps roughly the same pixel count; picking a megapixel preset keeps the shape. Sizes are rounded to multiples of 64, so both are approximate. Here one megapixel is 1024 × 1024.

With model browsing enabled on the server, the model and LoRA fields offer your installed files, filtered to LoRAs compatible with the model where that is known. You can always type a filename.

**Configuration JSON** is for everything else. It checks the configuration as you type, and can format, sort keys, copy, paste, and list problems. Editing in the form leaves settings it doesn't show untouched.

![Configuration form](screenshots/project-settings.png)

<!-- Uncomment once captured: ![Configuration JSON editor](screenshots/configuration-json.png) -->

### Project settings

The **Settings** tab has three parts:

- **Categories** — Drag to reorder categories and switch them on or off for this project. Subject always comes first. **Re-render all captions** then updates the captions of all unlocked tagged entries.
- **Configuration** and **Configuration JSON** — The project default. **Load preset** copies in a preset. **Apply to all entries** overwrites every entry's configuration and cannot be undone.

<!-- Uncomment once captured: ![Project category settings](screenshots/project-categories.png) -->

## Reference images

The **References** tab holds source images for the project. Add them with **Add images** or by dropping them onto the window. Identical files are only added once.

![References](screenshots/reference-library.png)

Attach up to six to an entry in its generation settings. They are sent to Draw Things as moodboard images.

Each image shows how many entries use it. Select one to open the inspector, **⌘**-click to select several, and double-click to view it full size. You can:

- **Append to all entries** — Add one image to every entry that has room
- **Replace in all entries** — Make the selected images (up to six) every entry's references
- **Export** — Copy the files to a folder
- **Remove** — Delete the image and detach it from any entry using it

## Entries and prompts

In the **Dataset Builder**, click **New** to add an entry. Drag an entry's thumbnail, name, or caption onto another entry to reorder. The entry's number sets its filename on export.

Each entry header has four buttons:

![Entry header buttons](screenshots/entry-header-buttons.png)

| Button | Action |
|---|---|
| Generation settings (sliders) | Edit name, prompt, seed, references, and configuration |
| Caption (speech bubble) | Open the Caption Editor |
| Add images (photo with +) | Import image files into this entry |
| Generate (sparkles) | Generate one image; requires a connection |

Right-click the header to generate, **Sweep candidates** (discard every candidate in the entry), insert an entry before or after, add images, or delete the entry. **Deleting an entry removes its images immediately, without confirmation.**

### Generation settings

- **Prompt** tab — Name, prompt, and negative prompt, with the seed and reference images alongside. A random seed is used for each image unless **Use custom** is on.
- **Configuration** and **Configuration JSON** tabs — This entry's configuration, with a **Load preset** menu.

<!-- Uncomment once captured: ![Entry generation editor](screenshots/generation-editor-prompt.png) -->
<!-- Uncomment once captured: ![Entry configuration](screenshots/generation-editor-configuration.png) -->

## Macros

A macro is a named piece of prompt text, such as a character description, that you can reuse across a project. Define it on the **Macros** tab, then write `<Name>` in any prompt or negative prompt.

- In the generation settings, **Insert macro** adds a reference and **Preview expanded** shows the prompt as it will be sent.
- Names ignore case and cannot contain `<`, `>`, or line breaks.
- Expansion happens once: a reference inside a macro's own text is sent literally.
- An undefined reference is sent as written. An empty macro expands to nothing. Both show a warning.
- The Macros tab shows how many entries use each macro and lists undefined references, with a **Create** button.
- **Renaming a macro does not update prompts** that use the old name.

Macros belong to one project. The image inspector shows both the prompt as sent and as written.

<!-- Uncomment once captured: ![Macros](screenshots/macros.png) -->

## Prompt templates

Templates reuse a set of prompts across projects. In the Dataset Builder's **Templates** menu:

- **Save entries as template** — Stores every entry's name and prompt. Negative prompts, configurations, references, and macro text are not stored.
- **Load template into project** — **Append entries** adds new ones. **Replace entries** first deletes all existing entries *and their images*, without further confirmation.

New entries use the project's default configuration. If a template refers to a macro the project lacks, an empty one is created for you to fill in.

Open **Templates** in the sidebar to create, rename, duplicate, and delete templates, edit and reorder their prompts, and import or export them as JSON.

<!-- Uncomment once captured: ![Templates library](screenshots/template-library.png) -->

## Generating images

Connect to Draw Things first. There are two ways to generate:

- **One entry** — The sparkles button on the entry header makes one image.
- **All unfilled entries** — The red **Generate** button, shown in the toolbar on the Dataset Builder, covers every entry that has a prompt but no final image. Use **−** and **+** to set images per entry, up to 50.

![Generation controls](screenshots/generation-controls.png)

The button shows the number of entries it will generate for, followed by the images per entry when that is more than one (for example **×2**).

While jobs are waiting or running, an hourglass button appears in the toolbar. It opens the queue, with a live preview and step progress for the current job, **Pause** and **Resume**, cancel buttons for waiting jobs, and **Clear pending**.

New images arrive as candidates in the entry that requested them, whichever project you are viewing. **Disconnecting or quitting discards unfinished jobs.**

<!-- Uncomment once captured: ![Generation queue](screenshots/queue.png) -->

## Reviewing and ranking

![Dataset Builder](screenshots/dataset-builder.png)

| Rank | Meaning |
|---|---|
| **Final** (filled star) | The entry's chosen image. Choosing a new final moves the old one to shortlist. |
| **Shortlist** (outline star) | A strong alternative |
| **Candidate** (no badge) | Not yet judged; new images start here |
| **Discarded** (trash) | Hidden by default, and never exported |

The toolbar has an entry name filter, a show/hide toggle for each rank, and a thumbnail size slider. When any images are discarded, **Delete Discarded** permanently removes them.

### Selecting images

- Click to select, **⌘**-click to select several, and press **Esc** to clear the selection.
- Right-click an image to change its rank, export it, and (for generated images) recall, clone, or add it to references. Changing the rank of a selected image changes the whole selection.
- With images selected, a bar at the bottom ranks or exports them all.

Discarding an unselected final image from its menu, or a final in the Image Viewer, asks for confirmation. Discarding a selection does not.

### Image inspector

Selecting one image opens the inspector, showing its rank and, for generated images, the prompt, seed, model, sampler, size, steps, guidance, shift, LoRAs, and references. It offers:

- **Recall settings** — Copy that image's prompt, seed, configuration, and references back into its entry
- **Clone to new entry** — Create an entry with those settings and a copy of the image
- **Add to references** — Add the image to the References tab
- **Export image** and **Show in Finder**

<!-- Uncomment once captured: ![Image inspector](screenshots/image-inspector.png) -->

### Image Viewer

Double-click an image to open it in its own window.

- **←** and **→** move between an entry's images; **↑** and **↓** move between entries; **Esc** closes.
- Zoom to fit, or from 50% to 200%.
- Rank or discard the image from the bottom bar.

The viewer shows only the ranks visible in the Dataset Builder, and updates as images arrive or change.

<!-- Uncomment once captured: ![Image Viewer](screenshots/image-viewer.png) -->

## Using existing images

**Add images** on an entry copies files into it as candidates.

**Import folder** in the Dataset Builder turns an existing dataset into entries:

- Each image becomes a new entry named after the file, with the image ranked final.
- A `.txt` file with the same name becomes the entry's manual caption. Without one, the entry starts in Tagged mode.
- Images are stored as PNG. Converted images are rotated upright and lose their metadata; suitable PNGs are copied unchanged.
- Subfolders are not searched.

You see a summary before anything is imported, and a report of any skipped files afterwards. Cancelling during import adds nothing.

<!-- Uncomment once captured: ![Import folder](screenshots/import-folder.png) -->

## The tag library

Open **Tags** in the sidebar. The library is shared by all projects.

![Tag Library](screenshots/tag-library.png)

### Categories

A caption is built from categories in order. These are built in:

| Category | Selection | Prefix |
|---|---|---|
| Subject | Single | |
| Framing | Single | |
| Camera Angle | Single | |
| Pose | Single | |
| Gaze | Single | |
| Expression | Single | |
| Lighting | Single | |
| Hairstyle | Single | |
| Clothing | Multi | wearing |
| Held-Items | Multi | holding |
| Background-Location | Single | |

You can add your own categories and edit any category's name, prefix, enabled state, and audit thresholds. Single or multi-select is fixed when a category is created. Subject always stays first. Built-in categories can be disabled but not deleted.

- **Order and enabled state** here are defaults for new projects. Each project keeps its own, set in its **Settings** tab.
- **Name and prefix** apply to every project. After changing a prefix, use **Re-render all captions** in each project to update its caption previews.
- **New categories** appear in projects you create afterwards, not in existing ones.

### Tags

Select a category to search, add, or delete its tags. Adding a tag that matches an existing one is blocked, and a similar one asks you to confirm. Tags cannot be renamed. Deleting a tag tells you how many projects use it.

## Captioning

Click the speech bubble on an entry to open the **Caption Editor**, with the final image beside the caption.

![Caption Editor](screenshots/caption-editor.png)

### Caption modes

| Mode | Caption comes from |
|---|---|
| **Tagged** | Your tags, rendered automatically |
| **Manual** | Text you type |
| **Auto** | A vision model's response, which you can edit |

Switching from Tagged to Manual or Auto starts with the rendered caption if there is no text yet.

### Tagging

Each category has its own row:

- Click a suggestion chip to use a frequently used tag. Tags used in this project are weighted more heavily.
- Type in **Add…** to search, then pick a match or press **Return**. Return uses an exact match, or creates a new tag. It does not warn about similar tags, so check the suggestions first.
- A single-select category replaces its tag; a multi-select category adds to it.

Tags are joined with commas in category order. Multiple tags in one category are joined with "and", after the category's prefix:

```text
Tina, medium shot, standing, looking at viewer, window light, wearing white shirt and blue jeans, holding coffee mug
```

The **Tag preview** at the bottom always shows what your tags would produce.

### Automatic captioning

Click **Auto-caption** and choose a profile. It needs a final image and an unlocked entry, and captions one entry at a time. Set up profiles in [Connections](#captioning-profiles).

### Locking and drift

**Lock** freezes the caption's current text. It is exported exactly as locked, whatever happens to tags or settings later.

If a locked tagged entry's tags would now render differently, it is marked **Drifted**. Unlock it to take the new rendering, or leave it locked to keep the original.

## Bulk actions

The **Bulk actions** menu in the Dataset Builder changes every entry at once. Each action shows what it will change and asks for confirmation.

- **Bulk tag editor** — For each category, tick **Apply** to add the chosen tags to every entry, or **Remove all** to clear the category. Single-select tags are replaced; multi-select tags are added. Locked entries are skipped, and Manual or Auto captions keep their text.
- **Bulk generation settings** — Starts from the project default. Only ticked settings are written, and editing a setting ticks it. LoRAs are applied as a whole list. Locked entries are included, because locking only protects captions.
- **Demote all** — Move every final to shortlist, shortlist to candidate, or candidate to discarded. Discarded images remain until you delete them.

<!-- Uncomment once captured: ![Bulk actions menu](screenshots/bulk-actions-menu.png) -->
<!-- Uncomment once captured: ![Bulk tag editor](screenshots/bulk-tag-editor.png) -->
<!-- Uncomment once captured: ![Bulk generation settings](screenshots/bulk-generation-settings.png) -->

## Checking coverage

### Highlight missing

Choose a category in **Highlight missing** to outline every tagged entry that has no tag in it. A count shows how many are affected.

<!-- Uncomment once captured: ![Highlight missing](screenshots/highlight-missing.png) -->

### Audit

Click **Audit** to see how tags are spread across the dataset.

![Tag Audit](screenshots/caption-tag-audit.png)

The audit covers only **entries in Tagged mode that have a final image**, and states how many were included and excluded. For each category enabled in the project, it shows:

- **Coverage** — how many audited entries have any tag in the category
- **Frequency** — how often each tag appears, marked red at or above the category's high threshold (70% by default) and blue at or below its low threshold (10% by default)

## Exporting

Click **Export**, set a base name and scope, then choose a folder.

| Scope | Images exported for each entry |
|---|---|
| Finals only | The final |
| Finals and shortlist | The final and shortlisted images |
| All images | The final, shortlisted, and candidate images |

Only entries with a final image are exported, whatever the scope. Files are numbered by entry:

```text
Tina_001.png      the final image
Tina_001.txt      its caption
Tina_001-1.png    an additional image (no caption file)
```

Spaces and characters not allowed in filenames are removed from the base name, which is remembered for the project. Locked captions are exported as frozen; unlocked tagged captions are rendered from the current tags and settings.

> **Warning:** Before writing, export deletes **every file in the chosen folder whose name starts with the base name and an underscore** (for example `Tina_`). Choose a dedicated export folder.

To copy individual images without captions, use **Export** on an image selection.

<!-- Uncomment once captured: ![Export](screenshots/export.png) -->

## Your data and backups

LoRAForge is sandboxed. By default its data is inside:

```text
~/Library/Containers/euphoria-ai.LoRAForge/
```

| Data | Location |
|---|---|
| Projects and their images | The library folder shown in **General** settings |
| Tag library, configuration presets, connection and captioning profiles | The app's database in the container |
| Prompt templates | A file in the container |

To back up, quit LoRAForge and copy the container folder. If you moved the library, copy that folder too.

**Back up before upgrading or downgrading.** If LoRAForge cannot open its database, it replaces it with an empty one, which loses your tag library, presets, and profiles.

Each project bundle carries a copy of the categories and tags, refreshed when you switch away from the project, so importing it elsewhere brings its tags along.
