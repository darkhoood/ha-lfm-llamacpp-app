# Changelog

## 0.1.0

- First version: Liquid AI LFM2.5-1.2B-Instruct served by llama.cpp, web chat UI and OpenAI-compatible API on port 8081, so it can be installed next to the Qwen3.5 app (port 8080).
- Model downloaded once from Hugging Face and kept in the app storage.
- Sampling as recommended by Liquid AI (temperature 0.1, top-k 50, repetition penalty 1.05).
- The model stays loaded by default (`idle_sleep_seconds` 0), so the first question after a pause does not have to wait for a model reload.
- The log shows a READY block with the addresses to use, then runs a small self-test that mirrors the check Home Assistant performs when the llama.cpp integration is added, and reports the speed of the machine. Can be switched off with `self_test`.
- Real Docker health check (`/health`), so Home Assistant leaves the "Starting" state once the server answers.
- Options for context size, CPU threads, prompt cache, idle unload, self-test, sampling overrides, API key and extra arguments.
