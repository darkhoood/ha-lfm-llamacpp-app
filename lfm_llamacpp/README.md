# Home Assistant app: LFM2.5 Local Chat (llama.cpp)

Private text chat with Liquid AI's LFM2.5-1.2B-Instruct model, running locally
on your Home Assistant machine with llama.cpp. No cloud. Includes a web chat
page and an OpenAI-compatible API (port 8081).

Built for small x86-64 machines without a GPU. The first start downloads the
model (about 1.25 GB) once. Can be installed next to the Qwen3.5 app of the
same family (that one uses port 8080).

See [DOCS.md](DOCS.md) for the options and details.
