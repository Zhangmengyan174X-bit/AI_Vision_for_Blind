// utils/YoloDetector.ets
import { mindSporeLite } from '@kit.MindSporeLiteKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';

const NUM_BOXES = 8400;
const NUM_CLASSES = 80;

// 检测层阈值：低阈值保留候选，交给播报层分级
const DETECT_CONF_THRESHOLD = 0.18;
// 高置信阈值：达到后报具体名称
const HIGH_CONF_THRESHOLD = 0.45;

// 白名单：只保留避障核心类别，其余全部丢弃
const ALLOWED_CLASS_IDS: number[] = [
  0,  // 人
  1,  // 自行车
  2,  // 汽车
  3,  // 摩托车
  5,  // 公交车
  7,  // 卡车
  9,  // 红绿灯
  11, // 停止标志
  13, // 长椅
  39, // 瓶子
  41, // 杯子
  56, // 椅子
  60, // 餐桌
];

const COCO_LABELS: string[] = [
  '人', '自行车', '汽车', '摩托车', '飞机', '公交车', '火车', '卡车', '船',
  '红绿灯', '消防栓', '停止标志', '停车计时器', '长椅', '鸟', '猫', '狗',
  '马', '羊', '牛', '大象', '熊', '斑马', '长颈鹿', '背包', '雨伞',
  '手提包', '领带', '行李箱', '飞盘', '滑雪板', '单板滑雪', '运动球',
  '风筝', '棒球棒', '棒球手套', '滑板', '冲浪板', '网球拍', '瓶子',
  '红酒杯', '杯子', '叉子', '刀', '勺子', '碗', '香蕉', '苹果',
  '三明治', '橙子', '西兰花', '胡萝卜', '热狗', '披萨', '甜甜圈',
  '蛋糕', '椅子', '沙发', '盆栽', '床', '餐桌', '马桶', '电视',
  '笔记本电脑', '鼠标', '遥控器', '键盘', '手机', '微波炉', '烤箱',
  '烤面包机', '水槽', '冰箱', '书', '时钟', '花瓶', '剪刀', '泰迪熊',
  '吹风机', '牙刷'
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
  queuedAt?: number;
}

export class YoloDetector {
  private model: mindSporeLite.Model | null = null;
  private context: common.UIAbilityContext;
  private readonly MODEL_NAME: string = 'yolov8n.ms';
  private readonly INPUT_SIZE: number = 640;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  async loadModel(): Promise<boolean> {
    try {
      const rawFileContent: Uint8Array = await this.context.resourceManager.getRawFileContent(this.MODEL_NAME);
      const modelBytes = rawFileContent.slice();
      const modelBuffer = modelBytes.buffer as ArrayBuffer;

      const cpuConfig: mindSporeLite.CpuDevice = {
        threadNum: 4,
        threadAffinityMode: mindSporeLite.ThreadAffinityMode.BIG_CORES_FIRST,
        precisionMode: 'enforce_fp32'
      };
      const msContext: mindSporeLite.Context = { target: ['cpu'], cpu: cpuConfig };

      this.model = await mindSporeLite.loadModelFromBuffer(modelBuffer, msContext);
      hilog.info(0xFF00, 'YoloDetector', 'COCO 80类模型加载成功（CPU）');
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

      if (inputBuffer.length !== 3 * 640 * 640) {
        hilog.error(0xFF00, 'YoloDetector', `输入长度错误: ${inputBuffer.length}`);
        return [];
      }

      const inputShape = modelInputs[0].shape;
      if (inputShape.length !== 4 || inputShape[0] !== 1 || inputShape[1] !== 3 ||
        inputShape[2] !== 640 || inputShape[3] !== 640) {
        hilog.error(0xFF00, 'YOLO', `输入 Tensor 形状异常: ${inputShape.join(',')}`);
        return [];
      }

      const inputData = inputBuffer.slice();
      modelInputs[0].setData(inputData.buffer as ArrayBuffer);

      const outputs: mindSporeLite.MSTensor[] = await this.model.predict(modelInputs);
      if (!outputs || outputs.length === 0) return [];

      const output = outputs[0];
      const shape = output.shape;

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

      if (maxClassId < 0) continue;
      if (maxClassScore < DETECT_CONF_THRESHOLD) continue;

      // 白名单：非避障类别直接丢弃
      if (!ALLOWED_CLASS_IDS.includes(maxClassId)) continue;

      const cx = outputData[0 * NUM_BOXES + i] / this.INPUT_SIZE;
      const cy = outputData[1 * NUM_BOXES + i] / this.INPUT_SIZE;
      const w = outputData[2 * NUM_BOXES + i] / this.INPUT_SIZE;
      const h = outputData[3 * NUM_BOXES + i] / this.INPUT_SIZE;

      if (w <= 0 || h <= 0 || w > 1.5 || h > 1.5) continue;

      // 分级播报：高置信报具体名称，中置信报“障碍物”
      let label = '障碍物';
      if (maxClassScore >= HIGH_CONF_THRESHOLD && maxClassId < COCO_LABELS.length) {
        label = COCO_LABELS[maxClassId];
      }

      results.push({
        label: label,
        labelId: maxClassId,
        score: maxClassScore,
        box: { left: cx - w / 2, top: cy - h / 2, width: w, height: h }
      });
    }

    results.sort((a, b) => b.score - a.score);

    if (results.length > 0) {
      console.info(`[探步识别] 最高分：${results[0].label}，置信度：${results[0].score.toFixed(3)}，候选数：${results.length}`);
    }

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

          if (iou > 0.50) {
            keep = false;
            break;
          }
        }
      }
      if (keep) nmsResults.push(candidates[i]);
    }
    return nmsResults;
  }

  release(): void {
    if (this.model !== null) this.model = null;
  }
}