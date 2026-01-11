## 1.Architecture design
```mermaid
graph TD
  A["用户浏览器"] --> B["Gradio Web UI"]
  B --> C["Python 推理服务(app.py)"]
  C --> D["DiffSynth-Engine Pipelines"]
  D --> E["Qwen-Image-2512 + Turbo LoRA(本地模型文件)"]
  D --> F["Wan Video Pipeline(本地/缓存模型文件)"]
  C --> G["GPU/CPU 计算资源(torch)"]

  subgraph "Presentation Layer"
    B
  end

  subgraph "Application Layer"
    C
    D
  end

  subgraph "Model Assets"
    E
    F
  end

  subgraph "Compute Layer"
    G
  end
```

## 2.Technology Description
- Frontend: Gradio（由 Python 服务提供 UI 与交互）
- Backend: Python（单体应用）+ diffsynth_engine + torch
- Media I/O: imageio + numpy（视频帧写入与格式处理）
- External Services: 无（模型通过 modelscope download 拉取到本地目录）

## 3.Route definitions
| Route | Purpose |
|-------|---------|
| / | 单页应用入口；包含语言切换与图像/视频两页签交互 |

## 4.API definitions (If it includes backend services)
无：当前通过 Gradio 事件回调在同一进程内完成推理调用，不对外暴露独立 REST API。

## 5.Server architecture diagram (If it includes backend services)
无独立分层服务：单进程 Python 应用（UI + 推理）一体化。

## 6.Data model(if applicable)
无：不依赖数据库与持久化业务数据（仅本地模型与输出文件写入目录）。
