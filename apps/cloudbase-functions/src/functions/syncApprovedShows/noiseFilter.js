const NOISE_PATTERNS = [
  /经营性互联网文化单位/,
  /网络文化经营许可证/,
  /营业性演出许可证.*(?:设立|变更|延续|注销)/,
  /申请设立.*演出经纪机构/,
  /申请从.*进口.*艺术品/,
  /艺术品进出口/,
  /社会艺术水平考级/,
  /旅行社业务/,
  /文物拍卖/,
  /游戏游艺设备/,
  /导游资格/,
  /驻场演出/,
];

export function isLikelyShowApprovalTitle(title) {
  if (typeof title !== "string") return false;
  const text = title.trim();
  if (!text) return false;
  for (const pattern of NOISE_PATTERNS) {
    if (pattern.test(text)) return false;
  }
  return true;
}
