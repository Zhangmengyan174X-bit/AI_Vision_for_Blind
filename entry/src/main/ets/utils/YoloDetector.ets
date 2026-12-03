// utils/YoloDetector.ets
import { mindSporeLite } from '@kit.MindSporeLiteKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';

const NUM_BOXES = 8400;
const NUM_CLASSES = 10;
const CONF_THRESHOLD = 0.25;

const TANBU_LABELS: string[] = [
  '人', '汽车', '两轮车', '锥桶', '围挡',
  '台阶', '路沿', '杆子', '墙与门', '其他障碍物'
];


export interface BoundingBox {
  left: number;
  top: number;
  width: number;
  height: number;
}

export interface DetectedObject {
  label: string;
  labelId: number;
  score: number;
  box: BoundingBox;
  speechText?: string;
  queuedAt?: number; // 【新增】用于记录入队时间
}

export class YoloDetector {
  private model: mindSporeLite.Model | null = null;
  private context: common.UIAbilityContext;
  private readonly MODEL_NAME: string = 'tanbu10-yolov8n.ms';
  private readonly INPUT_SIZE: number = 640;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  async loadModel(): Promise<boolean> {
    if (TANBU_LABELS.length !== NUM_CLASSES) {
      hilog.error(0xFF00, 'YoloDetector', '类别映射表异常');
      return false;
    }

    // 【新增日志提示】提醒开发者在真机上看 Log 确认
    hilog.info(0xFF00, 'YoloDetector', '类别表校验通过：10 类路障模型');
    try {
      const rawFileContent: Uint8Array = await this.context.resourceManager.getRawFileContent(this.MODEL_NAME);

      // 【内存修复】使用 slice 确保拿到纯净的 buffer
      const modelBytes = rawFileContent.slice();
      const modelBuffer = modelBytes.buffer as ArrayBuffer;

      const cpuConfig: mindSporeLite.CpuDevice = {
        threadNum: 4,
        threadAffinityMode: mindSporeLite.ThreadAffinityMode.BIG_CORES_FIRST,
        precisionMode: 'enforce_fp32'
      };
      const msContext: mindSporeLite.Context = { target: ['cpu'], cpu: cpuConfig };

      this.model = await mindSporeLite.loadModelFromBuffer(modelBuffer, msContext);
      hilog.info(0xFF00, 'YoloDetector', '探步 10 类模型加载成功（CPU）');
      return true;
    } catch (error) {
      const e = error as BusinessError;
      hilog.error(0xFF00, 'YoloDetector', `模型加载失败: code=${e.code}, message=${e.message}`);
      return false;
    }
  }

  async detect(inputBuffer: Float32Array): Promise<DetectedObject[]> {
    if (this.model === null || !inputBuffer) return [];

    try {
      const modelInputs: mindSporeLite.MSTensor[] = this.model.getInputs();
      if (!modelInputs || modelInputs.length === 0) return [];

      // 【内存修复】输入同样使用 slice
      // 【核心修复】强制校验输入长度，必须是 3 * 640 * 640 = 1228800
      if (inputBuffer.length !== 3 * 640 * 640) {
        hilog.error(0xFF00, 'YoloDetector', `输入长度错误: ${inputBuffer.length}`);
        return [];
      }

      // 【新增】校验 Tensor Shape
      const inputShape = modelInputs[0].shape;
      if (inputShape.length !== 4 || inputShape[0] !== 1 || inputShape[1] !== 3 || inputShape[2] !== 640 || inputShape[3] !== 640) {
        hilog.error(0xFF00, 'YOLO', `输入 Tensor 形状异常: ${inputShape.join(',')}`);
        return [];
      }

      const inputData = inputBuffer.slice();
      modelInputs[0].setData(inputData.buffer as ArrayBuffer);

      const outputs: mindSporeLite.MSTensor[] = await this.model.predict(modelInputs);
      if (!outputs || outputs.length === 0) return [];

      const output = outputs[0];
      const shape = output.shape;

      // 【输出校验】严格检查 [1, 605, 8400]
      if (shape.length !== 3 || shape[0] !== 1 || shape[1] !== NUM_CLASSES + 4 || shape[2] !== NUM_BOXES) {
        hilog.error(0xFF00, 'YOLO', `输出结构异常: ${shape.join(',')}`);
        return [];
      }

      return this.parseOutput(outputs);
    } catch (error) {
      const e = error as BusinessError;
      hilog.error(0xFF00, 'YoloDetector', `推理失败: code=${e.code}, message=${e.message}`);
      return [];
    }
  }

  private parseOutput(outputs: mindSporeLite.MSTensor[]): DetectedObject[] {
    if (!outputs || outputs.length === 0) return [];
    const rawData = outputs[0].getData();
    if (!rawData) return [];

    const outputData = new Float32Array(rawData);
    const expectedLength = (NUM_CLASSES + 4) * NUM_BOXES;
    if (outputData.length !== expectedLength) {
      hilog.error(0xFF00, 'YOLO', `输出数据长度异常: ${outputData.length}, 预期: ${expectedLength}`);
      return [];
    }
    const results: DetectedObject[] = [];


    for (let i = 0; i < NUM_BOXES; i++) {
      let maxClassScore = 0;
      let maxClassId = -1;

      for (let c = 0; c < NUM_CLASSES; c++) {
        const classScore = outputData[(4 + c) * NUM_BOXES + i];
        if (classScore > maxClassScore) {
          maxClassScore = classScore;
          maxClassId = c;
        }
      }

      if (maxClassScore < CONF_THRESHOLD || maxClassId < 0) continue;

      let label = '障碍物';
      if (maxClassId < TANBU_LABELS.length) {
        label = TANBU_LABELS[maxClassId];
      }

      // 坐标除以 640
      const cx = outputData[0 * NUM_BOXES + i] / this.INPUT_SIZE;
      const cy = outputData[1 * NUM_BOXES + i] / this.INPUT_SIZE;
      const w = outputData[2 * NUM_BOXES + i] / this.INPUT_SIZE;
      const h = outputData[3 * NUM_BOXES + i] / this.INPUT_SIZE;

      if (w <= 0 || h <= 0 || w > 1.5 || h > 1.5) continue;

      results.push({
        label: label,
        labelId: maxClassId,
        score: maxClassScore,
        box: { left: cx - w / 2, top: cy - h / 2, width: w, height: h }
      });
    }

    results.sort((a, b) => b.score - a.score);


    // 【诊断日志】在控制台打印最高分的物体
    if (results.length > 0) {
      console.info(`[探步识别] 发现目标：${results[0].label}，置信度：${results[0].score.toFixed(3)}，本帧共发现：${results.length} 个候选`);
    }

    // 【性能优化】限制候选框数量，防止 CPU 卡顿
    const candidates = results.slice(0, 300);
    const nmsResults: DetectedObject[] = [];

    for (let i = 0; i < candidates.length; i++) {
      let keep = true;
      for (let j = 0; j < nmsResults.length; j++) {
        if (candidates[i].labelId === nmsResults[j].labelId) {
          const boxA = candidates[i].box;
          const boxB = nmsResults[j].box;

          const xA = Math.max(boxA.left, boxB.left);
          const yA = Math.max(boxA.top, boxB.top);
          const xB = Math.min(boxA.left + boxA.width, boxB.left + boxB.width);
          const yB = Math.min(boxA.top + boxA.height, boxB.top + boxB.height);

          const interArea = Math.max(0, xB - xA) * Math.max(0, yB - yA);
          const unionArea = boxA.width * boxA.height + boxB.width * boxB.height - interArea;
          const iou = unionArea > 0 ? interArea / unionArea : 0;

          if (iou > 0.45) {
            keep = false;
            break;
          }
        }
      }
      if (keep) {
        nmsResults.push(candidates[i]);
      }
    }
    return nmsResults;
  }

  release(): void {
    if (this.model !== null) this.model = null;
  }
}