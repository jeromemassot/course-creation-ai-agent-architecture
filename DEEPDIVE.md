# Architecture Analysis: Course Creation AI Agent

This document provides a deep dive into the architecture of the Course Creation AI Agent, a distributed multi-agent system built using Google's **Agent Development Kit (ADK)** and the **Agent-to-Agent (A2A)** protocol.

## 1. System Overview

The system is designed as a set of decoupled microservices, each responsible for a specific stage of the course creation process.

```mermaid
graph TD
    User((User)) -->|Topic| Orchestrator[Orchestrator Service :8000]
    
    subgraph "Distributed Microservices"
        Orchestrator -- A2A --> Researcher[Researcher Agent :8001]
        Orchestrator -- A2A --> Judge[Judge Agent :8002]
        Orchestrator -- A2A --> ContentBuilder[Content Builder Agent :8003]
    end
    
    Researcher -->|Search| GoogleSearch[Google Search Tool]
    Judge -->|Evaluate| LLM_Judge[LLM Verification]
    ContentBuilder -->|Write| LLM_Writer[Course Generation]
```

## 2. Core Technologies

### Agent Development Kit (ADK)
ADK provides the primitives for building agents:
*   **`Agent` (LlmAgent)**: Used in the leaf services (Researcher, Judge, Content Builder) for specialized reasoning.
*   **`SequentialAgent` & `LoopAgent`**: Used in the Orchestrator to define the workflow.
*   **`Runner`**: The engine that executes the agents and manages session history.

### Agent-to-Agent (A2A) Protocol
A2A is the communication backbone that allows independent agents to collaborate:
*   **Discovery**: Agents expose an **Agent Card** at `/.well-known/agent.json`.
*   **Encapsulation**: The Orchestrator treats remote agents as `RemoteA2aAgent` proxies. It doesn't need to know their internal tools or model choice.
*   **Handshake**: A JSON-RPC based handshake ensures compatibility before execution.

## 3. Implementation Details

### State Management in a Distributed System
Since agents are remote, they don't share memory. The Orchestrator uses **Callbacks** to bridge this gap:
*   **`create_save_output_callback`**: Captures the text output from a `RemoteA2aAgent` and saves it to the Orchestrator's local `ctx.session.state`.
*   This state is then passed (or injected via prompts) to the next agent in the sequence.

### Custom Control Flow
The `EscalationChecker` (a `BaseAgent`) demonstrates how to implement custom logic within an ADK workflow:
```python
if feedback.get("status") == "pass":
    yield Event(..., actions=EventActions(escalate=True))
```
The `escalate=True` action signals the `LoopAgent` to terminate.

### A2A Server Integration
Each leaf agent uses a custom `AdkToA2aExecutor` to map A2A requests to ADK runner calls:
1.  Extracts `user_id` and `session_id` from A2A context.
2.  Converts A2A `Message` to ADK `genai_types.Content`.
3.  Calls `runner.run_async`.
4.  Streams results back as A2A fragments.

## 4. Deployment Strategies

### Local Deployment
*   Uses `uvicorn` to start 4 separate Python processes.
*   **Key Requirement**: Each service must define its `APP_URL` correctly so the A2A discovery handshake works (the `url` in the Agent Card must be reachable).

### Remote Deployment (Google Cloud Run)
*   Each agent is containerized (`Dockerfile` at each root).
*   **Orchestrator Configuration**: The Orchestrator requires environment variables pointing to the leaf agents' card URLs:
    *   `RESEARCHER_AGENT_CARD_URL` -> `https://researcher-.../.well-known/agent.json`
*   **Authentication**: Uses Application Default Credentials (ADC) for Vertex AI access.

---

## Agent Summary (from initial analysis)

The `content_builder` is a specialized microservice within the Course Creation AI Agent system. Its primary role is to act as the "Final Assembly" stage of the pipeline.

### Core Logic (`agent.py`)
- **Type**: Standard `LlmAgent` using Google's Agent Development Kit (ADK).
- **Model**: `gemini-2.5-pro`.
- **Instruction**: It is prompted as an expert course creator. It takes approved research findings and formats them into a professional, structured course module with a specific heading hierarchy (H1 for title, H2 for Table of Contents sections).

### Server & Communication (`server.py`)
- **Protocol**: Implements the **Agent-to-Agent (A2A)** protocol.
- **Microservice Wrapper**: Uses FastAPI to serve the agent. 
- **A2A Handshake**: It exposes an Agent Card at `/.well-known/agent.json`, which allows the `orchestrator` to discover its capabilities, name, and description.
- **Executor**: It features a custom `AdkToA2aExecutor` that maps ADK's event-based execution to A2A's JSON-RPC messages, supporting streaming of the generated content.

### Role in the System
In the distributed workflow (Research -> Judge -> Build), the `content_builder` is invoked only after the `judge` agent has approved the research gathered by the `researcher`. It consumes the `research_findings` stored in the session state and produces the final course content displayed to the user.