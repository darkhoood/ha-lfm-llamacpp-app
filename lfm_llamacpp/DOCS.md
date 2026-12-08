# LFM2.5 Local Chat (llama.cpp)

Runs Liquid AI's **LFM2.5-1.2B-Instruct** language model entirely on your own
Home Assistant machine, using [llama.cpp](https://github.com/ggml-org/llama.cpp).
No account, no cloud: your chats never leave your network. The only download is
the model file itself, once, from Hugging Face.

It is a small model (1.17 billion parameters) made for weak hardware. It should
be faster than 2B-class models such as Qwen3.5-2B (see *Speed and memory*), but
it knows less (see *What the model is good at*). If you also installed the
*Qwen3.5 Local Chat* app of this family, both can stay installed: they use
different ports (Qwen 8080, this one 8081). See *Comparing the two apps*.

You get

- a **web chat page** (the *Open Web UI* button on the app page), and
- an **OpenAI-compatible API** at `http://<app-hostname>:8081/v1` for other
  software. The hostname is on the *Info* tab of the app.

## First start

1. Optional: open the *Configuration* tab. The defaults are fine to begin with.
2. Press **Start** and watch the **Log** tab.
3. On the first start the app downloads the model (about 1.25 GB for the
   default file) into its own storage and then loads it. The log shows
   progress. The model stays stored, so later starts skip the download.
4. When the model is loaded the log shows a block that starts with **READY**.
   It lists the addresses to use. Right after it the app runs a **self-test**:
   one small question, the same kind Home Assistant sends when you add the
   integration. The log says whether it worked and how fast this machine is
   (tokens per second). On slow hardware this takes about a minute; a question
   you send in the meantime waits for it. Switch it off with the `self_test`
   option if you do not want it.
5. Press **Open Web UI** and chat.

Home Assistant shows the app as *Starting* until the server answers its health
check, then as *Started*. On the first start that is after the download, which
can take a while on a slow connection (after an hour Home Assistant shows
*Started* anyway). Later starts are ready in a minute or two.

The app does not start with Home Assistant by default, because the model needs
RAM (roughly 1.5 to 2 GB). Switch *Start on boot* on in the app page if you want
it always available.

## Use it as a chat assistant in Home Assistant

Needs a Home Assistant version that has the **llama.cpp** integration (2026.8 or
newer).

1. Start this app and wait for the READY block (and the self-test line) in the log.
2. In Home Assistant: **Settings > Devices & services > Add integration >
   llama.cpp**.
3. **URL**: `http://<app-hostname>:8081/v1`. The hostname is on the *Info* tab of
   this app and looks like `xxxxxxxx-lfm-llamacpp`. The address of your Home
   Assistant machine works too: `http://<IP address>:8081/v1`. Do not keep the
   suggested `http://localhost:8080/v1`: that is not this app. Leave *API key*
   empty unless you set one in the options.
4. **Failed to connect** means the address is wrong or the app is not running.
   Check it in a browser first: `http://<IP address>:8081/v1/models` must show
   a small block of text that contains `lfm2.5-1.2b-instruct`.
5. **Model**: pick `lfm2.5-1.2b-instruct` and submit. Home Assistant sends a
   test question now (twice), which can take up to a minute on slow hardware.
   Wait for it.
6. **Settings > Voice assistants > Add assistant**: choose any name and your
   language, and as **Conversation agent** pick the agent named after the model
   (it looks like *Lfm2.5 1.2b Instruct*). Leave *Prefer handling commands
   locally* on. Speech-to-text and Text-to-speech can stay *None*. Create it.
7. Open the new assistant and press **Agent settings**. Set
   - **AI tools**: nothing ticked (explained below),
   - **Recommended model settings**: off, then
     **Maximum tokens to return in response** 150, **Temperature** 0.1,
     **Top P** 1.0. (With the recommended settings on, Home Assistant sends
     temperature 0.7 and 3000 tokens with every question, which overrides what
     this app sets and suits this small model worse.)
   - **Instructions**: the default text is long. A short one such as
     *You are a helpful assistant. Answer briefly.* makes the first answer
     faster.

   Submit. Home Assistant sends its small test question once more.
8. Open the **Assist** icon (top right), pick this assistant in the dialog and
   ask something short. Do this only after step 7, because the default agent
   has *Device control* ticked, which makes every question extremely slow here.

**Why no AI tools?** With *Device control* ticked, Home Assistant adds the list
of your exposed devices and a description of every action to each request: many
thousands of tokens. On a weak CPU, reading that takes far longer than Home
Assistant waits (see below). With *Prefer handling commands locally* on, Home
Assistant's own matching still handles ordinary commands such as "turn on the
kitchen light" without any model.

**Time limit.** Home Assistant gives up after 5 minutes (*Timeout running
pipeline*). The model has to read the instructions and your question, then write
the answer. Keep the instructions short, keep *Maximum tokens* low, and keep the
model loaded (`idle_sleep_seconds` 0), because loading it again is part of that
time.

**An instant red "Sorry, I couldn't understand that"** does not come from this
model. It is the reply of Home Assistant's built-in agent, so the assistant you
are talking to is not using the llama.cpp agent. Check step 6 and the
assistant picker in the Assist dialog. A question that really reaches the model
takes a while, and the log of this app shows a request arriving.

## Options

| Option | Default | What it does |
| --- | --- | --- |
| `model_repo` | `LiquidAI/LFM2.5-1.2B-Instruct-GGUF` | Hugging Face repository (`owner/name`) with the GGUF file. |
| `model_file` | `LFM2.5-1.2B-Instruct-Q8_0.gguf` | The file to use. Q8_0 (1.25 GB) is closest to the original quality. `LFM2.5-1.2B-Instruct-QAD-Q4_0.gguf` (0.70 GB) and `LFM2.5-1.2B-Instruct-Q4_K_M.gguf` (0.73 GB) need less RAM. |
| `context_size` | 8192 | Tokens of chat history the model can keep. Costs little RAM with this model. |
| `threads` | 2 | CPU threads. Use `1` to leave a core for Home Assistant. |
| `prompt_cache_mb` | 256 | RAM for caching earlier prompts. `0` turns it off. |
| `idle_sleep_seconds` | 0 | Unload the model from RAM after this much idle time. `0` keeps it loaded (recommended). |
| `self_test` | on | Run the small self-test after start (see *First start*). |
| `temperature` | empty | Optional override. Empty = 0.1. |
| `top_p` | empty | Optional override. Empty = 1.0. |
| `api_key` | empty | Optional. If set, API clients must send it as a Bearer token. |
| `extra_args` | empty | Advanced: extra `llama-server` arguments separated by spaces (no quoting). |

The sampling values follow Liquid AI's recommendation: temperature 0.1, top-k 50
and repetition penalty 1.05 (top-p 1.0 and min-p 0 switch off llama.cpp's own
extra filters). They are the server defaults; a client that sends its own
values overrides them, and Home Assistant does unless *Recommended model
settings* is off.

To use another model from Hugging Face, change `model_repo` and `model_file`
together. Only single-file GGUF models are supported. If the file name is wrong
the log lists the files the repository has. A model you switch away from stays
stored in the app's data until you uninstall the app.

The QAD Q4_0 file is a 4-bit version that Liquid AI trained specifically to lose
little quality; [their blog post](https://www.liquid.ai/en/blog/qad) reports
about 97% of the full-precision average score. It is a good choice when RAM is
tight. The Q8_0 file stays the default because it is closest to the original.

## What the model is good at

According to Liquid AI, LFM2.5-1.2B-Instruct is recommended for **agentic tasks,
data extraction and RAG**, and **not** recommended for knowledge-intensive tasks
and programming. So it is better at working with text you give it than at
answering general-knowledge questions from memory: expect more wrong facts than
from bigger models, and do not rely on it for trivia. It does not think step by
step before answering (it is not a reasoning model), so there is no thinking
option.

Languages on the model card: English, Arabic, Chinese, French, German, Japanese,
Korean and Spanish. Other languages (for example Hungarian) are not on the list;
expect weaker answers there, or answers in English.

It has been reported that tool calls spanning several turns can trip over the
chat template inside the model file. Plain chat is not affected, and this app
does not use tools unless you tick *AI tools* in Home Assistant.

## Speed and memory

These are rough expectations for a dual-core 1.35 GHz AMD E1-6010 class CPU
without a GPU, **estimates, not measured for this model**:

- The default Q8_0 file needs roughly 1.5 to 2 GB of RAM while loaded.
- A 2B-class model (Qwen3.5-2B, Q8_0) measured about 1.3 tokens per second while
  reading the prompt and 0.6 while writing the answer on that kind of CPU. This
  model's file is about 40% smaller, so something like 1.5 times that is a fair
  guess: about 2 tokens per second reading and 1 writing. A token is about three
  quarters of a word.
- So a chat-only question with Home Assistant's default instructions (roughly
  100 tokens) takes around a minute before the first word, and a 60-token answer
  about another minute.
- On such a slow CPU the speed is limited more by calculation than by memory, so
  a smaller file saves RAM but is not necessarily much faster. The self-test line
  in the log gives the real numbers for your machine: change `model_file`,
  restart, and compare.

If Home Assistant feels sluggish while the model is answering, set `threads` to
`1`. The first lines of the log show your CPU and which SIMD instruction sets it
has; llama.cpp then loads the fastest CPU backend your processor supports.

## Comparing the two apps

- Install both; they do not interfere. Qwen uses port 8080, this app 8081.
- Start only one at a time. On a machine with 6 GB RAM, two loaded models plus
  Home Assistant do not fit comfortably. Stop one app before you start the other.
- Ask both the same questions in their web chat pages. The page shows the speed
  in tokens per second under each answer.

## Using the API from other software

```bash
curl http://<app-hostname>:8081/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"lfm2.5-1.2b-instruct","messages":[{"role":"user","content":"Hello"}]}'
```

Other apps on the same Home Assistant host reach it at
`http://<app-hostname>:8081/v1`. To keep it off your LAN, clear the host port in
the *Network* section of the app; the hostname route keeps working.

At startup llama-server logs a warning that no API key is set and that CORS
allows all origins. On a home network that is expected. Set `api_key` if other
people on your network should not be able to use the model.

## Updating llama.cpp

The app is built on the official `ghcr.io/ggml-org/llama.cpp:server` image. That
is a rolling tag, and Home Assistant pulls it again every time it builds the
app, so a rebuild brings the newest llama.cpp. To pin a specific llama.cpp
build, change the `FROM` line in the `Dockerfile` to a build tag such as
`server-b1234`. Tags are listed on the
[llama.cpp package page](https://github.com/ggml-org/llama.cpp/pkgs/container/llama.cpp).
After changing the `Dockerfile`, raise `version` in `config.yaml`, commit, reload
the app store in Home Assistant and update the app so it is rebuilt.

## Troubleshooting

- **The app stays on "Starting"**: it is still downloading or loading the model.
  Watch the log. The first start can take a long time on a slow connection.
- **"Installing (0%)" for a very long time**: Home Assistant builds the app on
  your machine and shows no progress while it does. On slow hardware the build
  can take a long time (it first pulls the base image, then installs a few small
  packages). Progress is visible under **Settings > System > Logs**, source
  *Supervisor*: *Starting build for ...* and later *Build ... done*. Do not
  start another install or update meanwhile.
- **Self-test FAILED in the log**: the log line says why (for example an HTTP
  error text from llama-server). Home Assistant's own check would fail the same
  way, so fix this first.
- **"Failed to connect" in Home Assistant**: wrong address, or the app is not
  running. See steps 3 and 4 of *Use it as a chat assistant in Home Assistant*.
- **"Timeout running pipeline"** in the Assist dialog: the answer took more than
  5 minutes. Shorten the instructions, lower *Maximum tokens*, keep
  `idle_sleep_seconds` at 0, and check the speed in the self-test line.
- **"The file ... does not exist in ..."**: the log prints the available
  files; copy one into `model_file`.
- **Download stopped**: just start the app again, it resumes.
- **App gets killed or the machine runs out of memory**: use the QAD Q4_0 or
  Q4_K_M file, lower `context_size`, and stop other heavy apps, including the
  Qwen app.
