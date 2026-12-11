import {
  parseOverseasShowLink,
  UnsupportedPlatformError
} from "../../../cloudbase-functions/src/functions/parseShowLink/overseas.js";

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store"
    }
  });
}

function isNonEmptyString(value) {
  return typeof value === "string" && value.trim().length > 0;
}

export async function handleParseShowLinkRequest(request, env = {}, { fetch = globalThis.fetch } = {}) {
  if (request.method !== "POST") {
    return json({ ok: false, error: { code: "METHOD_NOT_ALLOWED", message: "Only POST is supported" } }, 405);
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return json({ ok: false, error: { code: "INVALID_JSON", message: "Request body must be valid JSON." } }, 400);
  }

  if (!isNonEmptyString(body?.appInstanceId) || !isNonEmptyString(body?.appSignature)) {
    return json({
      ok: false,
      error: { code: "APP_AUTH_REQUIRED", message: "Generation calls require app-level authentication." }
    }, 401);
  }

  const url = body?.url;
  if (!isNonEmptyString(url)) {
    return json({
      ok: false,
      error: { code: "URL_REQUIRED", message: "A show link URL is required." }
    }, 400);
  }

  try {
    const draft = await parseOverseasShowLink(url, {
      ticketmasterApiKey: env?.TICKETMASTER_API_KEY,
      fetch
    });
    return json({ ok: true, draft }, 200);
  } catch (error) {
    const code = error instanceof UnsupportedPlatformError
      ? "UNSUPPORTED_PLATFORM"
      : "PARSE_FAILED";
    return json({
      ok: false,
      error: {
        code,
        message: error?.message ?? "Overseas link parsing failed."
      }
    }, 200);
  }
}

export async function onRequestPost(context) {
  return handleParseShowLinkRequest(context.request, context.env);
}
