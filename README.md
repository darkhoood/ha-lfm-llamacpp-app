# LFM2.5 Local Chat for Home Assistant (llama.cpp)

A Home Assistant app repository (apps were called add-ons before) with one app:

| App | What it does |
| --- | --- |
| **LFM2.5 Local Chat (llama.cpp)** | Runs Liquid AI's LFM2.5-1.2B-Instruct model locally with llama.cpp. Web chat page and OpenAI-compatible API on port 8081. No cloud. |

## Install

There are two ways.

**A. Next to the Qwen3.5 app (same GitHub repository).** Copy the
`lfm_llamacpp` folder into the repository that already holds `qwen_llamacpp`, so
both folders sit side by side at the top level, next to `repository.yaml`. Leave
the Qwen files as they are. In Home Assistant open **Settings > Apps > Install
app**, the **three dots menu** (top right) and press **Check for updates** (or
reload the page). The new app appears in the list.

**B. As a repository of its own.** Put this whole repository on GitHub and make
it **public**, because Home Assistant cannot read a private one.
`repository.yaml` and the `lfm_llamacpp` folder must be at the top level, not
inside another folder. In Home Assistant open **Settings > Apps > Install app**,
then the **three dots menu** (top right) > **Repositories**, paste the repository
URL, press **Add**, then **Close**, and reload the page.
(Older versions: Settings > Add-ons > Add-on store > three dots > Repositories.)

Then:

1. Open **LFM2.5 Local Chat (llama.cpp)** and press **Install**. Home Assistant
   builds it locally. It shows "Installing (0%)" without any progress for the
   whole build, which can take a long time on a slow machine. Wait for it to
   finish before starting anything else.
2. Press **Start** and watch the **Log** tab. The first start downloads the
   model (about 1.25 GB) once. When the log shows the **READY** block, press
   **Open Web UI**.

Options, connecting Home Assistant's llama.cpp integration, speed and memory
notes, and the API are described in [lfm_llamacpp/DOCS.md](lfm_llamacpp/DOCS.md).

## Layout

```
repository.yaml          repository name, read by Home Assistant
lfm_llamacpp/
  config.yaml            app definition and options
  Dockerfile             official llama.cpp server image plus jq
  run.sh                 reads options, downloads the model, starts llama-server
  translations/en.yaml   option labels shown in the UI
  DOCS.md  README.md  CHANGELOG.md
```
