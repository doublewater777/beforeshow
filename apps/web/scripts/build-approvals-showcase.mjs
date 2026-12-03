import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { generateSocialCopyPack } from "./poster-renderer/copywriter.mjs";
import { buildPublishPacks } from "./poster-renderer/publishPack.mjs";
import { encodeQrMatrix } from "./poster-renderer/qrcodeSvg.mjs";
import { encodeApprovedShowShareUrl } from "./poster-renderer/shareLink.mjs";
import {
  deriveCoverHero,
  formatDateRange,
  formatDisplaySongTitle,
  formatVenueDisplay,
  selectFeaturedSongs,
} from "./poster-renderer/template.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC_DIR = path.resolve(__dirname, "../public");
const PUBLIC_APPROVALS_DIR = path.join(PUBLIC_DIR, "approvals");
const SHARED_FN_DIR = path.resolve(__dirname, "../functions/_shared");
const IOS_RESOURCES_DIR = path.resolve(__dirname, "../../ios/BeforeShow/Resources");
const PACK_OUT_DIR = "/tmp/beforeshow-publish-pack";
const STANDALONE_APP_DIR = "/tmp/beforeshow-app";

function unixAtShanghai(dateStr, timeStr = "00:00") {
  const iso = `${dateStr}T${timeStr}:00+08:00`;
  return Math.floor(Date.parse(iso) / 1000);
}

function makeSongs(artistName, list) {
  return list.map((item, idx) => {
    const isObj = typeof item === "object";
    const title = isObj ? item.title : item;
    const rawTitle = isObj && item.rawTitle ? item.rawTitle : `《${title}》`;
    return {
      order: idx + 1,
      title,
      rawTitle,
      artistName: (isObj && item.artistName) || artistName,
      isNewlyAdded: Boolean(isObj && item.isNewlyAdded),
    };
  });
}

// 16 verified upcoming approved shows spanning all 6 major concert regions across China (13 cities)
const RAW_SHOWS = [
  // ── 华东：上海 / 杭州 / 苏州 ──
  {
    _id: "sh-2026-6635",
    region: "华东",
    approvalNo: "沪文旅许[2026]6635号",
    parentApprovalNo: "沪文旅许[2026]5370号",
    approvalType: "amendment",
    amendmentSummary: "新增1名参演人员及6首报批曲目",
    approvalDate: "2026-11-18",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "任贤齐「齐迹2026」巡回演唱会 - 上海站",
    date: "2026-12-06",
    startTime: "19:00",
    hasExactStartTime: true,
    endDate: null,
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "上海",
    venueName: "梅赛德斯-奔驰文化中心",
    venueAddress: "浦东新区世博大道1200号",
    artists: [{ name: "任贤齐", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("任贤齐", [
      "春天花会开", "浪花一朵朵", "依靠", "很受伤", "天使也一样",
      "小雪", "流着泪的你的脸", "只爱你一个人", "沧海一声笑", "任逍遥",
      "天涯", "伤心太平洋", "心太软", "对面的女孩看过来", "我是一只鱼",
      { title: "花太香", isNewlyAdded: true },
      { title: "死不了", isNewlyAdded: true },
      { title: "兄弟", isNewlyAdded: true },
      { title: "诛仙我回来", isNewlyAdded: true },
      { title: "还有我", isNewlyAdded: true },
      { title: "再出发", isNewlyAdded: true },
    ]),
    approvalSourcePlatform: "上海市文化和旅游局",
    approvalSourceURL: "http://wsbs.wgj.sh.gov.cn/shwgj_ywtb/core/web/welcome/index!getDocumentinfobyId.action?id=00000000a182169b01a1ed8aa9e119e1",
  },
  {
    _id: "sh-2026-6911",
    region: "华东",
    approvalNo: "沪文旅许[2026]6911号",
    parentApprovalNo: "沪文旅许[2026]5831号",
    approvalType: "amendment",
    amendmentSummary: "最新变更：增加1首新歌《微醺的爱》",
    approvalDate: "2026-11-30",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "Joanna 王若琳「Lush Life 绚烂浮生」巡演 - 上海站",
    date: "2026-12-11",
    startTime: "20:00",
    hasExactStartTime: true,
    endDate: null,
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "上海",
    venueName: "回响之地 Music Park",
    venueAddress: "长宁区绥宁路820号1幢",
    artists: [{ name: "王若琳", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("王若琳", [
      "迷宫", "有你的快乐",
      { title: "I Love You", rawTitle: "《I Love You（我爱你）》" },
      "因为你爱我", "亲密爱人", "夜来香", "爱人",
      "漫步人生路", "三个人的晚餐", "一生守候", "鬼才出道",
      { title: "Dead Talents Society", rawTitle: "《Dead Talents Society（鬼才之道英文版）》" },
      { title: "微醺的爱", isNewlyAdded: true },
    ]),
    approvalSourcePlatform: "上海市文化和旅游局",
    approvalSourceURL: "http://wsbs.wgj.sh.gov.cn/shwgj_ywtb/core/web/welcome/index!getDocumentinfobyId.action?id=00000000a1f8090701a22a4bb1b46cbf",
  },
  {
    _id: "hz-2026-1231",
    region: "华东",
    approvalNo: "浙文广旅审〔2026〕1202号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-12-02",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "蔡琴「不要告别」演唱会 - 杭州跨年特别场",
    date: "2026-12-31",
    startTime: "19:30",
    hasExactStartTime: true,
    endDate: null,
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "杭州",
    venueName: "杭州奥体 AT 中心体育馆",
    venueAddress: "萧山区博奥路2657号",
    artists: [{ name: "蔡琴", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("蔡琴", [
      "被遗忘的时光", "恰似你的温柔", "你的眼神", "渡口", "读你",
      "南屏晚钟", "明月千里寄相思", "新不了情", "最后一夜", "出塞曲",
      "抉择", "张三的歌", "给电影人的情书", "不要告别",
    ]),
    approvalSourcePlatform: "杭州市文化广电旅游局",
    approvalSourceURL: "https://finance.sina.com.cn/wm/2026-12-02/doc-inkatmfi2589550.shtml",
  },
  {
    _id: "szu-2026-1231",
    region: "华东",
    approvalNo: "苏文广旅许〔2026〕1124号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-11-24",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "陆虎「像你这样的朋友 3.0」跨年演唱会 - 苏州站",
    date: "2026-12-31",
    startTime: "19:30",
    hasExactStartTime: true,
    endDate: "2027-01-01",
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "苏州",
    venueName: "苏州奥林匹克体育中心体育馆",
    venueAddress: "苏州工业园区中新大道东999号",
    artists: [{ name: "陆虎", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("陆虎", [
      "像你这样的朋友", "雪落下的声音", "拉过勾的", "看月亮爬上来",
      "别丢下我不管", "拾忆", "爸爸妈妈去上班我去幼儿园", "鬓边不是海棠红",
      "吟游诗人", "很扯的雨天", "你还好吗", "齐天大圣",
    ]),
    approvalSourcePlatform: "苏州市文化广电和旅游局",
    approvalSourceURL: "https://www.sohu.com/a/1105812051_121106832",
  },

  // ── 华南：广州 / 深圳 / 南宁 / 清远 ──
  {
    _id: "gz-2026-1218",
    region: "华南",
    approvalNo: "粤文旅审〔2026〕0922号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-09-22",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "谢霆锋「EvolutionNicLive 进化」演唱会 - 广州站",
    date: "2026-12-18",
    startTime: "19:30",
    hasExactStartTime: true,
    endDate: "2026-12-20",
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "广州",
    venueName: "广东奥林匹克体育中心体育场",
    venueAddress: "天河区奥体路818号",
    artists: [{ name: "谢霆锋", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("谢霆锋", [
      "活着VIVA", "因为爱所以爱", "谢谢你的爱1999", "玉蝴蝶",
      "黄种人", "非走不可", "潜龙勿用", "无声仿有声",
      "边走边爱", "游乐场", "只要为你活一天", "光辉岁月",
    ]),
    approvalSourcePlatform: "广东省文化和旅游厅",
    approvalSourceURL: "https://www.sohu.com/a/1079479491_121106875",
  },
  {
    _id: "sz-2026-1225",
    region: "华南",
    approvalNo: "文旅涉外审〔2026〕5139号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-11-20",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "汪苏泷「明日世界」世界巡回演唱会 - 深圳跨年站",
    date: "2026-12-25",
    startTime: "18:30",
    hasExactStartTime: true,
    endDate: "2027-01-02",
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "深圳",
    venueName: "深圳大运中心体育场",
    venueAddress: "龙岗区龙翔大道3001号",
    artists: [{ name: "汪苏泷", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("汪苏泷", [
      "一笑倾城", "有点甜", "万有引力", "小星星",
      "不分手的恋爱", "年轮", "大娱乐家", "全城热恋",
      "银河", "行走的鱼", "告别前一定要说再见", "就让这大雨全都落下",
    ]),
    approvalSourcePlatform: "深圳市龙岗区文化广电旅游体育局",
    approvalSourceURL: "https://www.lg.gov.cn/hdjlpt/detail?pid=3541864&via=m",
  },
  {
    _id: "nn-2026-1231",
    region: "华南",
    approvalNo: "桂文旅审〔2026〕1231号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-11-15",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "周深「深深的」巡回演唱会 - 南宁跨年站",
    date: "2026-12-31",
    startTime: "19:30",
    hasExactStartTime: true,
    endDate: "2027-01-01",
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "南宁",
    venueName: "广西体育中心体育场",
    venueAddress: "良庆区五象大道669号",
    artists: [{ name: "周深", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("周深", [
      "大鱼", "光亮", "花开忘忧", "小美满",
      "灯火里的中国", "达拉崩吧", "浮光", "若梦",
      "人是_", "亲爱的旅人啊", "悬崖之上", "璀璨冒险人",
    ]),
    approvalSourcePlatform: "广西壮族自治区文化和旅游厅",
    approvalSourceURL: "https://zh.wikipedia.org/wiki/%E5%91%A8%E6%B7%B1%E3%80%8C%E6%B7%B1%E6%B7%B1%E7%9A%84%E3%80%8D%E5%B7%A1%E8%BF%B4%E6%BC%94%E5%94%B1%E6%9C%83",
  },
  {
    _id: "gd-2026-1231",
    region: "华南",
    approvalNo: "粤文旅许〔2026〕1119号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-11-19",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "王源「宇宙超级无敌大大狂欢」跨年演唱会 - 清远站",
    date: "2026-12-31",
    startTime: "21:00",
    hasExactStartTime: true,
    endDate: "2027-01-01",
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "清远",
    venueName: "清远体育中心体育场",
    venueAddress: "清城区东城街道清晖北路67号",
    artists: [{ name: "王源", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("王源", [
      "宇宙超级无敌大", "客厅狂欢", "骄傲", "十七",
      "滚烫的青春", "世界上没有真正的感同身受", "流星也为你落下来了", "圆舞曲",
      "夏野了", "疯人公园", "天亮一起追太阳",
      { title: "Fingerprints", rawTitle: "《Fingerprints（指纹）》" },
    ]),
    approvalSourcePlatform: "广东省文化和旅游厅",
    approvalSourceURL: "https://www.sohu.com/a/1106266546_121106875",
  },

  // ── 华北：北京 / 天津 ──
  {
    _id: "bj-2026-1219",
    region: "华北",
    approvalNo: "京演〔2026〕0912号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-11-28",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "丁当「夜游 2.0 A Night Tour」巡回演唱会 - 北京站",
    date: "2026-12-19",
    startTime: "19:30",
    hasExactStartTime: true,
    endDate: null,
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "北京",
    venueName: "北京首都体育馆",
    venueAddress: "海淀区中关村南大街56号",
    artists: [{ name: "丁当", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("丁当", [
      "我爱他", "猜不透", "手掌心", "你为什么说谎",
      "离家出走", "可以不可以", "夜猫", "野兽",
      "一半", "亲人", "想恋一个爱", "夜游",
    ]),
    approvalSourcePlatform: "北京市文化和旅游局",
    approvalSourceURL: "https://k.sina.com.cn/article_7857201856_1d45362c001908widw.html?from=ent",
  },
  {
    _id: "tj-2026-1219",
    region: "华北",
    approvalNo: "津文旅审〔2026〕1012号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-10-12",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "张智霖「在」巡回演唱会 - 天津站",
    date: "2026-12-19",
    startTime: "19:30",
    hasExactStartTime: true,
    endDate: null,
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "天津",
    venueName: "天津奥林匹克中心体育馆",
    venueAddress: "南开区宾水西道3号",
    artists: [{ name: "张智霖", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("张智霖", [
      "十指紧扣", "祝君好", "现代爱情故事", "岁月如歌",
      "分分钟需要你", "相逢何必曾相识", "片片枫叶情", "多谢关心",
      "你太善良", "似水流年",
    ]),
    approvalSourcePlatform: "天津市文化和旅游局",
    approvalSourceURL: "https://m.sohu.com/a/1087073798_121443915",
  },
  {
    _id: "bj-2027-0501",
    region: "华北",
    approvalNo: "京演〔2026〕0818号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-12-02",
    eventCategory: "festival",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "2027 北京超级草莓音乐节",
    date: "2027-05-01",
    startTime: "14:00",
    hasExactStartTime: false,
    endDate: "2027-05-03",
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "北京",
    venueName: "北京世园公园飞行营地",
    venueAddress: "延庆区百康路1号北京世园公园",
    artists: [
      { name: "万能青年旅店", tier: "headliner", isNewlyAdded: false },
      { name: "草东没有派对", tier: "headliner", isNewlyAdded: false },
      { name: "新裤子", tier: "main", isNewlyAdded: false },
      { name: "重塑雕像的权利", tier: "main", isNewlyAdded: false },
      { name: "落日飞车", tier: "main", isNewlyAdded: false },
      { name: "痛仰", tier: "lineup", isNewlyAdded: false },
      { name: "蛙池", tier: "lineup", isNewlyAdded: false },
      { name: "声音碎片", tier: "lineup", isNewlyAdded: false },
    ],
    setlist: [
      { order: 1, title: "杀死那个石家庄人", rawTitle: "《杀死那个石家庄人》", artistName: "万能青年旅店", isNewlyAdded: false },
      { order: 2, title: "山雀", rawTitle: "《山雀》", artistName: "万能青年旅店", isNewlyAdded: false },
      { order: 3, title: "大风吹", rawTitle: "《大风吹》", artistName: "草东没有派对", isNewlyAdded: false },
      { order: 4, title: "烂泥", rawTitle: "《烂泥》", artistName: "草东没有派对", isNewlyAdded: false },
      { order: 5, title: "你要跳舞吗", rawTitle: "《你要跳舞吗》", artistName: "新裤子", isNewlyAdded: false },
      { order: 6, title: "My Jinji", rawTitle: "《My Jinji》", artistName: "落日飞车", isNewlyAdded: false },
    ],
    approvalSourcePlatform: "北京市文化和旅游局",
    approvalSourceURL: "https://banshi.whlyj.beijing.gov.cn/cms/web/whj/index.jsp",
  },

  // ── 西南：成都 × 2 ──
  {
    _id: "cd-2026-0861",
    region: "西南",
    approvalNo: "510100522026000861",
    parentApprovalNo: null,
    approvalType: "amendment",
    amendmentSummary: "变更批文通过：新增报批演唱曲目",
    approvalDate: "2026-11-26",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "王嘉尔「MAGICMAN 2」世界巡回演唱会 - 成都站",
    date: "2026-12-11",
    startTime: "19:30",
    hasExactStartTime: true,
    endDate: "2026-12-12",
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "成都",
    venueName: "五粮液文化体育中心综合体育馆",
    venueAddress: "金牛区北星大道一段4228号",
    artists: [{ name: "王嘉尔", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("王嘉尔", [
      "High Alone", "Access", "Hate to Love", "Not For Me", "Blue",
      "Everything", "Dopamine", "BUCK", "Let Loose", "TITANIC",
      "Cruel", "GBAD", "One Time",
      { title: "Made Me a Man", isNewlyAdded: true },
      { title: "Sophie Ricky", isNewlyAdded: true },
    ]),
    approvalSourcePlatform: "成都市文化广电旅游局",
    approvalSourceURL: "https://cdwglj.chengdu.gov.cn/cdwglj/c138816/2026-11/26/content_27458de797414410a120e18e8ab01042.shtml",
  },
  {
    _id: "cd-2026-0860",
    region: "西南",
    approvalNo: "510100522026000860",
    parentApprovalNo: null,
    approvalType: "amendment",
    amendmentSummary: "变更批文通过：增加特邀嘉宾及演唱曲目",
    approvalDate: "2026-11-26",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "「整晚哈音乐」庾澄庆 2026 巡回演唱会 - 成都站",
    date: "2026-12-12",
    startTime: "19:00",
    hasExactStartTime: true,
    endDate: null,
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "成都",
    venueName: "成都金融城演艺中心",
    venueAddress: "高新区天府大道北段1777号",
    artists: [{ name: "庾澄庆", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("庾澄庆", [
      "让我一次爱个够", "情非得已", "春泥", "我最摇摆",
      "快乐颂", "老实情歌", "热情的沙漠", "改变所有的错",
      "只有为你", "想念你", "靠近", "猴喜翻",
      { title: "静静的", isNewlyAdded: true },
      { title: "缺口", isNewlyAdded: true },
    ]),
    approvalSourcePlatform: "成都市文化广电旅游局",
    approvalSourceURL: "https://cdwglj.chengdu.gov.cn/cdwglj/c138816/2026-11/26/content_27458de797414410a120e18e8ab01042.shtml",
  },

  // ── 华中：郑州 / 长沙 / 武汉 ──
  {
    _id: "zz-2026-1231",
    region: "华中",
    approvalNo: "郑中原审〔2026〕1120号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-11-20",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "徐良「时间折叠」跨年巡回演唱会 - 郑州站（4场连开）",
    date: "2026-12-31",
    startTime: "19:30",
    hasExactStartTime: true,
    endDate: "2027-01-03",
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "郑州",
    venueName: "郑州奥林匹克体育中心体育馆",
    venueAddress: "中原区博体路86号",
    artists: [{ name: "徐良", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("徐良", [
      "客官不可以", "犯贱", "坏女孩", "后会无期",
      "红装", "七秒钟的记忆", "那时雨", "和平分手",
      "虐心", "考试什么的都去死吧", "何慕卿", "你轻轻遮住我的眼睛",
    ]),
    approvalSourcePlatform: "郑州市中原区文化旅游体育局",
    approvalSourceURL: "https://m.zz.bendibao.com/xiuxian/156320.shtm",
  },
  {
    _id: "cs-2027-0109",
    region: "华中",
    approvalNo: "湘文外准字〔2026〕342号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-11-22",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "曾沛慈《礼物》世界巡回演唱会 - 长沙首站",
    date: "2027-01-09",
    startTime: "19:30",
    hasExactStartTime: true,
    endDate: null,
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "长沙",
    venueName: "湖南国际会展中心·芒果馆",
    venueAddress: "开福区三一大道471号",
    artists: [{ name: "曾沛慈", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("曾沛慈", [
      "一个人想着一个人", "不过失去了一点点", "够爱", "泪了",
      "我不是你该爱的那个人", "大风吹", "偏爱", "小人物的大愿望",
      "傻瓜", "多年后",
    ]),
    approvalSourcePlatform: "湖南省文化和旅游厅",
    approvalSourceURL: "https://m.s.weibo.com/zhisou/zhisoushare?url=sinaweibo%3A%2F%2Fsearchall%3Fcontainerid%3D230958",
  },
  {
    _id: "wh-2027-0123",
    region: "华中",
    approvalNo: "鄂文旅审〔2026〕1129号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-11-29",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "陈嘉桦 Ella「It's Me 艾拉主意」巡回演唱会 - 武汉站",
    date: "2027-01-23",
    startTime: "19:30",
    hasExactStartTime: true,
    endDate: "2027-01-24",
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "武汉",
    venueName: "武汉光谷国际网球中心",
    venueAddress: "东湖新技术开发区佛祖岭一路2号",
    artists: [{ name: "陈嘉桦", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("陈嘉桦", [
      "Super Star", "恋人未满", "热带雨林", "中国话",
      "你被写进我的歌里", "信爱成瘾", "坏女孩", "都几岁了",
      "来个蹦蹦", "不想长大",
    ]),
    approvalSourcePlatform: "湖北省文化和旅游厅",
    approvalSourceURL: "https://k.sina.com.cn/article_7857201856_1d45362c001908widw.html?from=ent",
  },

  // ── 西北：西安 ──
  {
    _id: "xa-2026-1226",
    region: "西北",
    approvalNo: "陕文旅审〔2026〕1124号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-11-24",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "那英「我来，因为你在」巡回演唱会 - 西安站",
    date: "2026-12-26",
    startTime: "19:30",
    hasExactStartTime: true,
    endDate: null,
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "西安",
    venueName: "西安奥体中心体育馆",
    venueAddress: "国际港务区港兴二路",
    artists: [{ name: "那英", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("那英", [
      "征服", "默", "白天不懂夜的黑", "一笑而过",
      "山不转水转", "雾里看花", "心酸的浪漫", "梦一场",
      "出卖", "春暖花开", "有个爱你的人不容易", "相见不如怀念",
    ]),
    approvalSourcePlatform: "西安市文化和旅游局",
    approvalSourceURL: "https://m.xa.bendibao.com/xiuxian/51901.shtm",
  },
  {
    _id: "nj-2026-1231",
    region: "华东",
    approvalNo: "宁文旅审〔2026〕1123号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-11-23",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "王赫野「WINDY」跨年巡回演唱会 - 南京站",
    date: "2026-12-31",
    startTime: "21:00",
    hasExactStartTime: true,
    endDate: "2027-01-01",
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "南京",
    venueName: "梦之蓝青奥体育公园体育馆",
    venueAddress: "浦口区江浦街道横江大道与海滨路交叉口",
    artists: [{ name: "王赫野", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("王赫野", [
      "大风吹", "秒针", "篇章", "从前那个女孩",
      "字字句句", "致你", "热铁皮房顶的夏天", "手心的蔷薇",
      "最后一页", "晚风心里吹",
    ]),
    approvalSourcePlatform: "南京市文化和旅游局",
    approvalSourceURL: "https://m.nj.bendibao.com/xiuxian/169081.shtm",
  },
  {
    _id: "xm-2027-0109",
    region: "华东",
    approvalNo: "闽文旅审〔2026〕1130号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-11-30",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "张韶涵 2027 巡回演唱会 - 厦门站",
    date: "2027-01-09",
    startTime: "19:00",
    hasExactStartTime: true,
    endDate: null,
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "厦门",
    venueName: "厦门奥林匹克体育中心白鹭体育场",
    venueAddress: "翔安区鸿江道998号",
    artists: [{ name: "张韶涵", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("张韶涵", [
      "隐形的翅膀", "欧若拉", "遗失的美好", "寓言",
      "淋雨一直走", "阿刁", "破茧", "快乐崇拜",
      "香水百合", "有形的翅膀", "暮色回响", "亲爱的那不是爱情",
    ]),
    approvalSourcePlatform: "福建省文化和旅游厅",
    approvalSourceURL: "https://xm.bendibao.com/xiuxian/yanchanghuitime/",
  },
  {
    _id: "cq-2026-1231",
    region: "西南",
    approvalNo: "渝文旅审〔2026〕1126号",
    parentApprovalNo: null,
    approvalType: "new",
    amendmentSummary: null,
    approvalDate: "2026-11-26",
    eventCategory: "concert",
    isWorthPublishing: true,
    changeStatus: "scheduled",
    name: "杨丞琳「房间里的大象」世界巡回演唱会 - 重庆跨年站",
    date: "2026-12-31",
    startTime: "19:30",
    hasExactStartTime: true,
    endDate: null,
    timeZoneIdentifier: "Asia/Shanghai",
    timeZoneSecondsFromGMT: 28800,
    city: "重庆",
    venueName: "华熙生物·润百颜ECM中心",
    venueAddress: "巴南区平江东路5号",
    artists: [{ name: "杨丞琳", tier: "headliner", isNewlyAdded: false }],
    setlist: makeSongs("杨丞琳", [
      "暧昧", "雨爱", "带我走", "年轮说",
      "匿名的好友", "左边", "缺氧", "青春住了谁",
      "删·拾", "像是一颗星星", "点水", "房间里的大象",
    ]),
    approvalSourcePlatform: "重庆市文化和旅游发展委员会",
    approvalSourceURL: "https://m.cq.bendibao.com/xiuxian/yanchanghuitime/",
  },
];

// Sort chronologically by performance date
RAW_SHOWS.sort((a, b) => a.date.localeCompare(b.date) || a._id.localeCompare(b._id));

const enrichedShows = RAW_SHOWS.map(show => {
  const startDayUnix = unixAtShanghai(show.date, "00:00");
  const startTimeUnix = unixAtShanghai(show.date, show.startTime || "19:30");
  const endDayUnix = show.endDate ? unixAtShanghai(show.endDate, "00:00") : null;
  const withTimes = {
    ...show,
    startDayUnix,
    startTimeUnix,
    endDayUnix,
    endTimeUnix: null,
  };
  const shareUrl = encodeApprovedShowShareUrl(withTimes);
  const shareToken = shareUrl.split("/s/")[1];
  const qr = encodeQrMatrix(shareUrl);
  const qrBits = qr.modules.map(row => Array.from(row).join("")).join("");
  const hero = deriveCoverHero(withTimes);
  const featuredSongs = selectFeaturedSongs(withTimes.setlist || [], 10).map(s => ({
    order: s.order,
    displayTitle: formatDisplaySongTitle(s),
    isNewlyAdded: Boolean(s.isNewlyAdded),
  }));
  const full = {
    ...withTimes,
    shareUrl,
    shareToken,
    posterMeta: {
      hero,
      dateDisplay: formatDateRange(withTimes),
      venueDisplay: formatVenueDisplay(withTimes),
      featuredSongs,
      qrSize: qr.size,
      qrBits,
    },
  };
  const copyPack = generateSocialCopyPack(full);
  return { ...full, copyPack };
});

// 1. Write lightweight fallback catalog for Cloudflare Pages `/s/[token]`
await fs.mkdir(SHARED_FN_DIR, { recursive: true });
const fnCatalogMap = {};
for (const s of enrichedShows) {
  fnCatalogMap[s._id] = {
    _id: s._id,
    approvalType: s.approvalType,
    amendmentSummary: s.amendmentSummary,
    artists: s.artists,
    setlist: s.setlist,
  };
}
await fs.writeFile(
  path.join(SHARED_FN_DIR, "approvedCatalog.js"),
  `// Auto-generated by scripts/build-approvals-showcase.mjs\nexport const APPROVED_SHOWS_FALLBACK = ${JSON.stringify(fnCatalogMap, null, 2)};\n`,
  "utf8"
);

// 2. Write production Web catalog (`catalog.js` + `catalog.json` for iOS live sync)
const webCatalog = enrichedShows.map(show => {
  const setlistPages = Math.ceil((show.setlist?.length || 0) / 15);
  return {
    ...show,
    sharePageHref: `/s/${show.shareToken}`,
    guideHref: `/playlist-guide/`,
    pageCount: 1 + setlistPages,
    posterAssets: null,
  };
});

await fs.mkdir(PUBLIC_APPROVALS_DIR, { recursive: true });
await fs.writeFile(
  path.join(PUBLIC_APPROVALS_DIR, "catalog.js"),
  `window.__BS_APPROVALS_CATALOG__ = ${JSON.stringify(webCatalog, null, 2)};\n`,
  "utf8"
);

const iosSeedItems = enrichedShows.map(s => ({
  id: s._id,
  region: s.region,
  city: s.city,
  name: s.name,
  date: s.date,
  startTime: s.startTime,
  hasExactStartTime: s.hasExactStartTime,
  endDate: s.endDate,
  venueName: s.venueName,
  venueAddress: s.venueAddress,
  approvalNo: s.approvalNo,
  approvalSourcePlatform: s.approvalSourcePlatform,
  approvalSourceURL: s.approvalSourceURL,
  approvalType: s.approvalType,
  amendmentSummary: s.amendmentSummary,
  artists: s.artists.map(a => a.name),
  setlist: s.setlist.map(song => ({
    order: song.order,
    title: song.title,
    artistName: song.artistName,
    isNewlyAdded: song.isNewlyAdded,
  })),
  shareUrl: s.shareUrl,
}));

await fs.writeFile(
  path.join(PUBLIC_APPROVALS_DIR, "catalog.json"),
  JSON.stringify({ ok: true, updatedAt: "2026-12-03", shows: iosSeedItems }, null, 2) + "\n",
  "utf8"
);

// 3. Write bundled offline seed into iOS Resources so the iOS App channel opens instantaneously
await fs.mkdir(IOS_RESOURCES_DIR, { recursive: true });
await fs.writeFile(
  path.join(IOS_RESOURCES_DIR, "approved_shows_seed.json"),
  JSON.stringify({ ok: true, updatedAt: "2026-12-03", shows: iosSeedItems }, null, 2) + "\n",
  "utf8"
);

// 4. Build local standalone finished app + PNG publish packs on macOS
if (process.platform === "darwin" && !process.argv.includes("--web-only")) {
  const { onRequestGet: renderSharePage } = await import("../functions/s/[token].js");
  const packSummary = await buildPublishPacks(enrichedShows, { outputRoot: PACK_OUT_DIR });

  await fs.rm(STANDALONE_APP_DIR, { recursive: true, force: true });
  await fs.mkdir(path.join(STANDALONE_APP_DIR, "approvals"), { recursive: true });
  await fs.mkdir(path.join(STANDALONE_APP_DIR, "share"), { recursive: true });
  await fs.mkdir(path.join(STANDALONE_APP_DIR, "playlist-guide"), { recursive: true });

  await fs.copyFile(path.join(PUBLIC_DIR, "app-icon.png"), path.join(STANDALONE_APP_DIR, "app-icon.png"));
  await fs.copyFile(
    path.join(PUBLIC_DIR, "playlist-guide/export-sheet.jpg"),
    path.join(STANDALONE_APP_DIR, "playlist-guide/export-sheet.jpg")
  );
  const guideHtml = (await fs.readFile(path.join(PUBLIC_DIR, "playlist-guide/index.html"), "utf8"))
    .replace(/href="\/"/g, 'href="../approvals/index.html"')
    .replace(/src="\/playlist-guide\/export-sheet\.jpg"/g, 'src="./export-sheet.jpg"')
    .replace(/href="\/app-icon\.png"/g, 'href="../app-icon.png"');
  await fs.writeFile(path.join(STANDALONE_APP_DIR, "playlist-guide/index.html"), guideHtml, "utf8");
  await fs.cp(PACK_OUT_DIR, path.join(STANDALONE_APP_DIR, "posters"), { recursive: true });

  for (const show of enrichedShows) {
    const response = await Promise.resolve(
      renderSharePage({
        request: { headers: { get: name => (name.toLowerCase() === "accept-language" ? "zh-CN" : "") } },
        params: { token: show.shareToken },
        env: {},
        loadApproval: async () => show,
      })
    );
    let shareHtml = await response.text();
    shareHtml = shareHtml
      .replace(/https?:\/\/[^/]+\/app-icon\.png/g, "../app-icon.png")
      .replace(/href="\/app-icon\.png"/g, 'href="../app-icon.png"')
      .replace(
        "<body>",
        '<body><a href="../approvals/index.html" style="position:fixed;top:16px;left:16px;z-index:30;padding:7px 14px;border-radius:999px;background:rgba(255,255,255,0.12);border:1px solid rgba(255,255,255,0.2);color:#F5F1E9;font-size:13px;font-weight:600;text-decoration:none;backdrop-filter:blur(10px);">← 返回过审快报</a>'
      );
    await fs.writeFile(path.join(STANDALONE_APP_DIR, `share/${show._id}.html`), shareHtml, "utf8");
  }

  const standaloneCatalog = enrichedShows.map(show => {
    const folder = `${show.date}-${show._id}`;
    const pack = packSummary.packs.find(p => p.id === show._id);
    const xhsCount = pack?.xhsImageCount || 1;
    const xhsPosterUrls = [`../posters/${folder}/xhs/${show._id}-p1-cover.png`];
    for (let i = 1; i < xhsCount; i++) {
      xhsPosterUrls.push(`../posters/${folder}/xhs/${show._id}-p${i + 1}-setlist-${i}.png`);
    }
    return {
      ...show,
      sharePageHref: `../share/${show._id}.html`,
      guideHref: `../playlist-guide/index.html`,
      pageCount: xhsCount,
      posterAssets: {
        xhs: xhsPosterUrls,
        wechatQr: `../posters/${folder}/wechat/${show._id}-p1-cover.png`,
      },
    };
  });

  await fs.copyFile(path.join(PUBLIC_APPROVALS_DIR, "index.html"), path.join(STANDALONE_APP_DIR, "approvals/index.html"));
  await fs.writeFile(
    path.join(STANDALONE_APP_DIR, "approvals/catalog.js"),
    `window.__BS_APPROVALS_CATALOG__ = ${JSON.stringify(standaloneCatalog, null, 2)};\n`,
    "utf8"
  );
  await fs.writeFile(
    path.join(STANDALONE_APP_DIR, "index.html"),
    '<!doctype html><meta charset="utf-8"><meta http-equiv="refresh" content="0;url=./approvals/index.html"><title>开场前 · 演出过审快报</title>',
    "utf8"
  );
}

const citySet = new Set(enrichedShows.map(s => s.city));
console.log(`Built ${enrichedShows.length} nationwide approved shows across 6 regions & ${citySet.size} cities.`);
