# NOTICE — 探步（Tanbu）第三方组件与数据来源

本应用「探步」（下称"本应用"）的整体源代码以 **GNU Affero 通用公共许可证第 3 版（AGPL-3.0）** 发布，
许可证全文见同目录 `LICENSE` 文件。你可以通过下面的仓库地址获取本应用的完整源代码（AGPL-3.0 第 13 条要求）：

- 源码仓库：<填写 GitCode / GitHub 仓库地址>
- 对应源码版本：v1.0.1（tag `v1.0.1`）

如果你修改本应用并通过网络向用户提供服务，或向他人分发本应用（包括安装包），
必须同样以 AGPL-3.0 提供修改后的完整源代码。

---

## 1. 目标检测模型

- 检测模型基于 **Ultralytics YOLOv8** 训练与导出，该框架以 AGPL-3.0 许可，版权所有 Ultralytics Inc.
  <https://github.com/ultralytics/ultralytics>
- 训练所用权重：`yolov8n.pt`（COCO 预训练，随 Ultralytics 发布，同样为 AGPL-3.0）。
- 本应用随包分发的 `yolov8n-tanbu10.onnx` / `.ms` 是在上述框架与权重基础上微调得到的衍生模型，
  按 AGPL-3.0 一并以相同许可提供。

## 2. 训练数据（CC BY 4.0）

本应用的障碍物识别模型在训练中使用了以下公开数据集，均为 **CC BY 4.0** 许可：

| 数据集 | 来源 | 许可 | 用途 |
|---|---|---|---|
| street-work | Roboflow 100（Hugging Face 镜像 `LibreYOLO/street-work`） | CC BY 4.0 | cone 锥桶、person 人 |
| road-traffic | Roboflow 100（镜像 `LibreYOLO/road-traffic`） | CC BY 4.0 | vehicle 车、two_wheeler 两轮车、step 台阶 |
| vehicles-q0x2v | Roboflow 100（镜像 `LibreYOLO/vehicles-q0x2v`） | CC BY 4.0 | vehicle 车（多车型补充） |
| construction-safety-gsnvb | Roboflow 100（镜像 `LibreYOLO/construction-safety-gsnvb`） | CC BY 4.0 | person 人（施工场景） |

原始数据由 Roboflow 社区贡献者采集与标注。本项目对其做了以下**修改**：
类别合并（把多个原始类别映射到本应用的 10 个类别）、标注格式转换（转 YOLO txt）、
按文件名哈希重新切分训练/验证/测试集。修改明细记录在 `dataset_v05/sources.json`。

CC BY 4.0 许可全文：<https://creativecommons.org/licenses/by/4.0/>

依据 CC BY 4.0 第 3(a) 条，署名如下：

> 本应用的障碍物识别模型在训练中使用了 Roboflow 100 的 street-work、road-traffic、
> vehicles-q0x2v、construction-safety-gsnvb 数据集（CC BY 4.0），原始数据由 Roboflow 社区贡献者标注，
> 本项目已做类别合并与格式转换。本应用与 Roboflow 官方无隶属关系，未获得其背书。

## 3. 未使用的数据源（说明）

以下数据源因许可限制**未**用于训练：COCO（图片来自 Flickr，条款复杂）、Cityscapes（非商用）、
BDD100K（商用需会员）、RDD2022（CC BY-SA 4.0，具有传染性）。

## 4. 其他第三方组件

| 组件 | 许可 |
|---|---|
| HarmonyOS / ArkTS SDK、MindSpore Lite（端侧推理） | 随 DevEco Studio / OpenHarmony 发布，按其各自许可使用 |
| CoreSpeechKit 离线语音合成 | HarmonyOS SDK 内置能力 |

本应用不集成任何广告、统计、推送、第三方登录 SDK，且不申请网络权限，所有识别与语音播报均在设备本地完成。

## 5. 免责

本应用是出行辅助工具，不能替代盲杖、导盲犬或他人陪护。语音提示基于模型识别结果，
可能存在漏检与误检，请在独立出行时保持谨慎。
