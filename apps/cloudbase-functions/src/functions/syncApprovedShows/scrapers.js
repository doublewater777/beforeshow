import { isLikelyShowApprovalTitle } from "./noiseFilter.js";

function stripHtmlTags(html) {
  return String(html ?? "")
    .replace(/<script[\s\S]*?<\/script>/gi, " ")
    .replace(/<style[\s\S]*?<\/style>/gi, " ")
    .replace(/<br\s*\/?>/gi, "\n")
    .replace(/<\/(?:tr|p|div|li|h\d)>/gi, "\n")
    .replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;/gi, " ")
    .replace(/&amp;/gi, "&")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&quot;/gi, '"')
    .replace(/[ \t]+/g, " ")
    .replace(/\n\s*\n+/g, "\n")
    .trim();
}

export function parseShanghaiApprovalHtml(html, sourceUrl) {
  const plainText = stripHtmlTags(html);
  const approvalNoMatch = plainText.match(/批文号[：:]\s*([^\s\n]+)/);
  const parentNoMatch = plainText.match(/原批文号[：:]\s*([^\s\n]*)/);
  const titleMatch = plainText.match(/演出名称[：:]\s*([^\n]+?)(?:\s+原批文号|$)/m);
  const approvalDateMatch = plainText.match(/(20\d{2}-\d{2}-\d{2})/);

  return {
    cityHint: "上海",
    sourcePlatform: "上海市文化和旅游局",
    sourceUrl,
    approvalNoHint: approvalNoMatch?.[1]?.trim() || null,
    parentApprovalNoHint: parentNoMatch?.[1]?.trim() || null,
    rawTitle: titleMatch?.[1]?.trim() || "",
    approvalDateHint: approvalDateMatch?.[1] || null,
    plainText,
  };
}

export function parseBeijingListHtml(html, baseUrl = "https://banshi.whlyj.beijing.gov.cn") {
  const results = [];
  const linkRegex = /<a[^>]+href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi;
  let match;
  while ((match = linkRegex.exec(String(html ?? ""))) !== null) {
    const href = match[1].trim();
    const rawTitle = stripHtmlTags(match[2]);
    if (!rawTitle.includes("批准") || !isLikelyShowApprovalTitle(rawTitle)) continue;
    const url = new URL(href, baseUrl).toString();
    results.push({ title: rawTitle, url });
  }
  return results;
}

export function parseNationalQrApprovalHtml(html, sourceUrl) {
  const plainText = stripHtmlTags(html);
  const titleMatch = plainText.match(/演出名称\s+([^\n]+)/);
  return {
    cityHint: null,
    sourcePlatform: "全国文化市场技术监管与服务平台",
    sourceUrl,
    rawTitle: titleMatch?.[1]?.trim() || "",
    plainText,
  };
}

/**
 * Parses weekly/batch approval HTML tables published by municipal & provincial bureaus
 * across China (e.g., Chengdu, Guangzhou, Shenzhen, Hangzhou, Suzhou, Wuhan, Changsha, Xi'an, Tianjin).
 */
export function parseProvincialTableHtml(html, { cityHint = "", sourcePlatform = "文化和旅游局", sourceUrl = "" } = {}) {
  const items = [];
  const rowRegex = /<tr[^>]*>([\s\S]*?)<\/tr>/gi;
  let rowMatch;
  while ((rowMatch = rowRegex.exec(String(html ?? ""))) !== null) {
    const cells = [];
    const cellRegex = /<t[dh][^>]*>([\s\S]*?)<\/t[dh]>/gi;
    let cellMatch;
    while ((cellMatch = cellRegex.exec(rowMatch[1])) !== null) {
      cells.push(stripHtmlTags(cellMatch[1]));
    }
    if (cells.length < 4) continue;
    const joined = cells.join(" | ");
    if (/许可决定编号|演出名称|行政相对人/.test(joined)) continue;
    const candidateTitle = cells.find(c => /演唱会|音乐节|专场|巡演|音乐会|Live/i.test(c)) || cells[2] || "";
    if (!candidateTitle || !isLikelyShowApprovalTitle(candidateTitle)) continue;
    const permitNo = cells.find(c => /\d{12,20}|许|准字|演〔/.test(c)) || null;
    items.push({
      cityHint,
      sourcePlatform,
      sourceUrl,
      approvalNoHint: permitNo,
      rawTitle: candidateTitle,
      plainText: joined,
    });
  }
  return items;
}
