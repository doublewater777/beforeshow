import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { formatCopyPackMarkdown, generateSocialCopyPack } from "./copywriter.mjs";
import { renderApprovedShowPosters } from "./renderPoster.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DEFAULT_FIXTURES_DIR = path.resolve(__dirname, "../../../../docs/specs/approved-shows/fixtures");

export async function buildPublishPacks(
  showsInput,
  { outputRoot = "/tmp/beforeshow-publish-pack" } = {}
) {
  const shows = Array.isArray(showsInput) ? showsInput : [showsInput];
  await fs.mkdir(outputRoot, { recursive: true });

  const summary = [];

  for (const show of shows) {
    const folderName = `${show.date || "undated"}-${show._id || "show"}`;
    const packDir = path.join(outputRoot, folderName);
    const xhsDir = path.join(packDir, "xhs");
    const wechatDir = path.join(packDir, "wechat");

    await fs.mkdir(xhsDir, { recursive: true });
    await fs.mkdir(wechatDir, { recursive: true });

    const [xhsRendered] = await renderApprovedShowPosters(show, { outputDir: xhsDir, mode: "xhs" });
    // For WeChat fan groups, render a single cover poster with scannable v1 ShowShareLink QR code
    const [wechatRendered] = await renderApprovedShowPosters(
      { ...show, setlist: show.setlist },
      { outputDir: wechatDir, mode: "wechat" }
    );

    const copyPack = generateSocialCopyPack(show);
    const copyMdPath = path.join(packDir, "copy.md");
    const copyJsonPath = path.join(packDir, "copy.json");

    await fs.writeFile(copyMdPath, formatCopyPackMarkdown(show, copyPack), "utf8");
    await fs.writeFile(
      copyJsonPath,
      JSON.stringify(
        {
          ...copyPack,
          xhsImages: xhsRendered.files,
          wechatQrImages: wechatRendered.files,
        },
        null,
        2
      ) + "\n",
      "utf8"
    );

    summary.push({
      id: show._id,
      name: show.name,
      packDir,
      recommendedTitle: copyPack.xiaohongshu.titles[0],
      xhsImageCount: xhsRendered.files.length,
      wechatQrCover: wechatRendered.files[0],
      copyMdPath,
      shareUrl: copyPack.shareUrl,
    });
  }

  const indexMd = [
    "# 开场前 · 演出批文首发图文包总览",
    "",
    ...summary.map(
      (item, i) =>
        `${i + 1}. **${item.name}**（\`${item.id}\`）\n   - 推荐小红书标题：\`${item.recommendedTitle}\`\n   - 小红书无码套图：${item.xhsImageCount} 张（\`${item.packDir}/xhs/\`）\n   - 微信群扫码首图：\`${item.wechatQrCover}\`\n   - 多平台现成文案：\`${item.copyMdPath}\`\n   - 分享直达深链：${item.shareUrl}`
    ),
    "",
  ].join("\n");

  await fs.writeFile(path.join(outputRoot, "INDEX.md"), indexMd, "utf8");
  return { outputRoot, packs: summary };
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const args = process.argv.slice(2);
  const outIdx = args.indexOf("--out");
  const outputRoot = outIdx !== -1 && args[outIdx + 1] ? args[outIdx + 1] : "/tmp/beforeshow-publish-pack";
  const skip = new Set(outIdx !== -1 ? [outIdx, outIdx + 1] : []);
  let inputFiles = args.filter((_, i) => !skip.has(i));

  if (inputFiles.length === 0) {
    const entries = await fs.readdir(DEFAULT_FIXTURES_DIR);
    inputFiles = entries
      .filter(name => name.endsWith(".json"))
      .sort()
      .map(name => path.join(DEFAULT_FIXTURES_DIR, name));
  }

  const shows = await Promise.all(
    inputFiles.map(async f => JSON.parse(await fs.readFile(path.resolve(f), "utf8")))
  );
  const result = await buildPublishPacks(shows, { outputRoot });
  console.log(JSON.stringify(result, null, 2));
}
