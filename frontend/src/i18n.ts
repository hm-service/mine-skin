/**
 * 极简 i18n：与后端 `i18n/` 同一套策略 —— **键是点号分层的符号名，语言文件是 JSON**。
 *
 * 用法：
 * - 模板 / 代码里都 `import { t } from "@/i18n"`：`t("upload.drop")`、
 *   带变量就按位置传 `t("library.stats", skins, capes, favorites)`，文案里写 `{0}`、`{1}`…
 * - 语言文件在 `frontend/i18n/`（`zh-cn.lang` / `en-us.lang`），随构建进包，不额外请求
 * - 键写错不静默：查不到就原样回键（后端 `T()` 同样），漏配一眼能看出来
 *
 * 语言选择存在 localStorage，不进账号；切换后直接 reload（文案散在模板里，重载最省事）。
 */
import enUS from "../i18n/en-us.lang?raw";
import zhCN from "../i18n/zh-cn.lang?raw";

const STORAGE_KEY = "sms.locale";
const SOURCE = "zh-Hans";

export const LANGUAGES = [
  { id: "zh-Hans", label: "简体中文", short: "中" },
  { id: "en", label: "English", short: "EN" },
] as const;

export type Locale = (typeof LANGUAGES)[number]["id"];

type Catalog = Record<string, string>;

/** 语言标识 → 文案表。 */
const catalogs: Record<Locale, Catalog> = {
  "zh-Hans": JSON.parse(zhCN) as Catalog,
  en: JSON.parse(enUS) as Catalog,
};

// 两份语言文件的键集必须一模一样：少一条就在加载时炸出来，不静默回退到中文。
const sourceKeys = Object.keys(catalogs[SOURCE]);
const englishKeys = Object.keys(catalogs.en);
for (const key of sourceKeys) {
  if (!(key in catalogs.en)) throw new Error(`en-us.lang is missing ${key}`);
}
for (const key of englishKeys) {
  if (!(key in catalogs[SOURCE]))
    throw new Error(`zh-cn.lang is missing ${key}`);
}

/** 把浏览器给的 / 存下来的语言串归一成我们支持的两种之一（认不出来返回空串）。 */
function normalizeLocale(value: string | null | undefined): Locale | "" {
  const text = String(value || "").toLowerCase();
  if (text.startsWith("en")) return "en";
  if (text.startsWith("zh")) return SOURCE;
  return "";
}

/** 当前界面语言：先是用户选的，其次跟浏览器，最后简体中文。 */
export function getLocale(): Locale {
  try {
    const saved = normalizeLocale(localStorage.getItem(STORAGE_KEY));
    if (saved) return saved;
  } catch {
    /* 隐私模式下 localStorage 可能不可写，忽略 */
  }
  return normalizeLocale(navigator.language) || SOURCE;
}

export function setLocale(id: string): void {
  const next = normalizeLocale(id) || SOURCE;
  try {
    localStorage.setItem(STORAGE_KEY, next);
  } catch {
    /* 同上 */
  }
  location.reload();
}

export function currentLanguage() {
  const current = getLocale();
  return LANGUAGES.find((language) => language.id === current) ?? LANGUAGES[0];
}

export function otherLanguage() {
  const current = getLocale();
  return LANGUAGES.find((language) => language.id !== current) ?? LANGUAGES[0];
}

/** 取文案：变量按位置替换 {0}、{1}…；运行时查不到就原样回键，坏键不会被静默吞掉。 */
export function t(key: string, ...args: (string | number)[]): string {
  let text = catalogs[getLocale()][key];
  if (text === undefined) return key;
  args.forEach((value, index) => {
    text = text.split(`{${index}}`).join(String(value));
  });
  return text;
}

/**
 * 每个页面在挂载前调一次：把 <html lang> 与页面标题换成当前语言。
 *
 * title 传**已经翻好**的标题（调用处写 `t("title.library")`）。
 */
export function applyDocumentLocale(title: string): void {
  document.documentElement.lang = getLocale();
  document.title = title;
}
