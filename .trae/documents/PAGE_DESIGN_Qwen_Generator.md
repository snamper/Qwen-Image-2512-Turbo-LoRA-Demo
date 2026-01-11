# 页面设计文档（Desktop-first）

## 全局设计（适用于全站）

### Layout
- 主要布局：桌面优先的“双栏表单 + 结果预览”结构。
- 栅格策略：外层容器 `max-width: 1200px` 居中；内容区使用 Flexbox：左侧输入列（约 40%～45%）+ 右侧结果列（约 55%～60%）。
- 间距与对齐：8px 基础间距；区块间 16–24px；表单控件垂直堆叠对齐。
- 响应式：
  - ≥1200px：双栏固定展示。
  - 768–1199px：双栏但缩小预览高度。
  - <768px：改为单栏，结果区下移；页签保持可点击切换。

### Meta Information
- Title（中文）：Qwen-Image-2512 Turbo LoRA 生成器
- Title（English）：Qwen-Image-2512 Turbo LoRA Generator
- Description（中文）：极速图像生成 + 视频生成演示，支持中英双语切换。
- Description（English）：High-performance image & video generation demo with bilingual UI.
- Open Graph：
  - `og:title` / `og:description` 随语言切换同步更新
  - `og:type=website`

### Global Styles
- 主题：深色专业风格（更贴近商业化产品控制台/生成器工具）
- 背景色：`#0B0F19`
- 面板色：`#111827`
- 边框色：`#1F2937`
- 主色（Primary）：`#6366F1`
- 强调色（Accent）：`#22C55E`
- 文本色：主文本 `#E5E7EB`；次级文本 `#9CA3AF`
- 字体：
  - 中文：PingFang SC / Noto Sans SC
  - 英文：Inter / system-ui
- 组件状态：
  - Primary Button：默认主色填充；Hover 提亮 5–8%；Disabled 透明度 60%
  - Link：主色下划线 Hover
  - 输入框：聚焦时边框主色、轻微外发光

### 中英双语（i18n）交互规范
- 语言切换入口：顶部右侧一个 `Segmented Control`（“中文 / English”）或下拉选择。
- 切换行为：即时生效，不刷新页面；影响所有可见文本（标题、说明、Label、Placeholder、按钮、状态提示）。
- 文案策略：同一语义的中英文本长度差异需考虑控件宽度（尤其是 Slider Label 与按钮）。

---

## 页面：生成器主页

### Page Structure
1. 顶部品牌区（Header）
2. 产品说明区（Intro / Value Props）
3. 主工作区（Tabs + 双栏）
   - 左：输入与参数
   - 右：输出预览与状态
4. 示例区（仅图像页签）

### Sections & Components

#### 1) 顶部品牌区（Header）
- 左侧：Logo（可点击外链） + 产品名（随语言切换）
- 右侧：语言切换控件
- 视觉：固定高度 56–64px；底部细分割线（边框色）

**推荐文案（可随语言切换）**
- 中文产品名：Qwen-Image-2512 Turbo LoRA 生成器
- 英文产品名：Qwen-Image-2512 Turbo LoRA Generator

#### 2) 产品说明区（Intro）
- 内容：一段“商业化/正式”产品说明（加粗关键卖点），并提供模型说明链接（文本链接样式）。
- 结构：
  - 标题（H2）：如“极速生成 · 更高分辨率 · 更低等待”
  - 说明（Body）：2–3 行，避免过长

#### 3) 主工作区：页签（Tabs）
- Tabs：
  - Tab 1：图像（Image）
  - Tab 2：视频（Video）
- 交互：点击切换；切换后保留各自表单值（避免用户丢失输入）。

---

### Tab：图像（Image）

#### 左栏：输入与参数
- Textarea：Text Prompt
  - 中文 Label：文本提示词
  - 英文 Label：Text Prompt
  - Placeholder：随语言切换
- Slider：Width / Height（512–2512，步进 64）
- Slider：Inference Steps（4/8 两档）
- Slider：CFG Scale（1.0–7.5）
- Number：Seed（支持输入 -1 表示随机；状态文案需解释）
- Primary Button：Generate Image

#### 右栏：结果与状态
- Image Preview：固定高度（桌面建议 560–640px），保持等比显示
- Status 文本框：展示成功、OOM 降级重试提示、或错误信息

#### 示例区（Examples）
- 位置：主工作区下方
- 行为：点击示例后自动填充 Prompt 与参数

---

### Tab：视频（Video）

#### 左栏：输入与参数
- Textarea：Video Prompt
- Textarea：Negative Prompt
- Image Uploader：Optional Input Image（可空）
- Slider：Width / Height（384–1280，步进 64）
- Slider：Frames（17–121，步进 8）
- Slider：FPS（8–30）
- Slider：Steps（8–40）
- Number：Seed
- Primary Button：Generate Video

#### 右栏：结果与状态
- Video Preview：16:9 或 1:1 自适应；桌面高度建议 420–520px
- Status 文本框：展示成功或错误信息

---

## 关键文案（建议 i18n Key）
| Key | 中文 | English |
|-----|------|---------|
| app.title | Qwen-Image-2512 Turbo LoRA 生成器 | Qwen-Image-2512 Turbo LoRA Generator |
| tab.image | 图像 | Image |
| tab.video | 视频 | Video |
| btn.genImage | 生成图像 | Generate Image |
| btn.genVideo | 生成视频 | Generate Video |
| status.success | 生成成功！ | Generation successful! |
| status.errorPrefix | 错误： | Error: |
| field.prompt | 文本提示词 | Text Prompt |
| field.videoPrompt | 视频提示词 | Video Prompt |
| field.negativePrompt | 负向提示词 | Negative Prompt |
| field.seed | 随机种子 | Seed |
