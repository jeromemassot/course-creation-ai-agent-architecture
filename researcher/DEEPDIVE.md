# Deep Dive: Architecture of the Researcher Agent

## 1. System Overview
The **Researcher Agent** is a specialized microservice within the AI Agent Architecture. Its primary responsibility is to gather comprehensive and accurate information on a given topic using the web. It operates as an independent service, communicating with the Orchestrator via the **Agent-to-Agent (A2A)** protocol.

## 2. Core Architectural Components

| Component | Responsibility |
| :--- | :--- |
| **`Agent`** (@[researcher/app/agent.py](file:///home/j_massot/Ai%20Agent%20Architecture%20Course/course-creation-ai-agent-architecture/researcher/app/agent.py)) | Defines the "brain": instructions, model choice (`gemini-2.5-pro`), and tool access. |
| **`App`** | Packages the agent with a name (`researcher`) and metadata for discovery. |
| **`tools.google_search`** | A built-in ADK tool that allows the agent to perform real-time web searches. |
| **`server.py`** (@[researcher/app/server.py](file:///home/j_massot/Ai%20Agent%20Architecture%20Course/course-creation-ai-agent-architecture/researcher/app/server.py)) | Hosts the agent as a FastAPI service and bridges it to the A2A protocol. |

## 3. The "Brain" (Agent Logic)
The researcher uses a sophisticated orchestration of instructions:
*   **Search & Discover**: It is explicitly told to use `google_search` for every query.
*   **Refinement Loop**: The agent is designed to be iterative. If it receive feedback (e.g., from a Judge agent via the Orchestrator), it uses that feedback to refine its subsequent searches.
*   **Structured Output**: It summarizes findings clearly, preparing the data for the next stage of the pipeline (The Judge or Content Builder).

## 4. Tool Integration: Google Search
The `google_search` tool is the researcher's primary capability. Unlike the `content_builder`, which is a "pure reasoning" agent, the researcher is an **Active Tool-User**.
*   **Encapsulation**: The agent doesn't need to know *how* to call the Google Search API; it just calls the `google_search` function provided by the ADK.
*   **Observation**: When the agent calls the tool, the ADK `Runner` captures the results and feeds them back into the LLM's context.

## 5. A2A Microservice Integration
The `server.py` implements the same robust bridging pattern as other agents in the system:
*   **`AdkToA2aExecutor`**: Translates A2A (JSON-RPC) requests into ADK (`run_async`) executions.
*   **Agent Card**: Publishes the agent's identity at `/.well-known/agent.json` on port `8001`.
*   **Dual-App Pattern**: Separates the A2A protocol logic (`a2a_app`) from the web infrastructure layer (`FastAPI`).

---

## 6. Architectural Weak Points & Enhancements

As discussed with the `content_builder`, the `researcher` has similar opportunities for improvement:

### 1. The "Ambiguous Input" Problem (Schemas)
The researcher currently takes a raw text input. 
*   **The Risk**: If the Orchestrator sends an ambiguous topic, the researcher might waste tokens searching for the wrong thing.
*   **Enhancement**: Define a strict **Input Schema** in the `AgentCard`. For example:
    ```json
    {
      "topic": "Quantum Computing",
      "target_audience": "Beginners",
      "depth": "comprehensive"
    }
    ```
    This forces the caller to be specific, ensuring high-quality search results.

### 2. State Isolation & Integrity
The researcher is often the first step in a multi-turn loop.
*   **The Risk**: In a distributed system, if the server restarts (losing the `InMemorySessionService`), the researcher will lose its "memory" of previous search attempts.
*   **Enhancement**: Move to a **Persistent Session Service** (e.g., Firestore) to ensure search refinement history is never lost.

### 3. Tool Constraints & Safety
*   **Enhancement**: Configure tool parameters (like `max_results` or `region_code`) directly in the agent definition to prevent "infinite searching" or irrelevant results.

### 4. Health Monitoring
*   **Enhancement**: Add a `/health/runner` endpoint to verify that the internal ADK engine and the Google Search tool connection are both healthy.

---

## 7. Deployment & Environment
The researcher follows the same containerization and dependency standards:
*   **`Dockerfile`**: Uses `uv` for ultra-fast, frozen dependency synchronization and runs on port `8080`.
*   **`pyproject.toml`**: Explicitly locks `google-adk`, `fastapi`, and `a2a-sdk` versions for production stability.
*   **Tracing**: Instrumented with **OpenTelemetry** to provide full visibility into search latency and model reasoning.
