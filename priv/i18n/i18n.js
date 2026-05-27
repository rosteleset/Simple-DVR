(() => {
  const DEFAULT_LANGUAGE = "ru";
  const INDEX_URL = "/i18n/index.json";
  const CONFIG_URL = "/api/i18n";
  const LANGUAGE_STORAGE_KEY = "sesame-dvr-interface-language";
  const TRANSLATED_ATTRS = ["aria-label", "placeholder", "title", "alt"];
  const SKIP_TAGS = new Set(["SCRIPT", "STYLE", "TEXTAREA", "CODE", "PRE", "SVG"]);

  let index = null;
  let language = DEFAULT_LANGUAGE;
  let readyPromise = null;
  let observer = null;
  let pendingScan = false;
  const packs = {};
  let sourceKeyByValue = new Map();
  const textSources = new WeakMap();
  const attrSources = new WeakMap();

  function normalizeLanguage(value) {
    const raw = String(value || "").trim().toLowerCase().replace("_", "-");
    const short = raw.split("-")[0];
    const languages = index && index.languages ? Object.keys(index.languages) : [];
    if (languages.includes(raw)) return raw;
    if (languages.includes(short)) return short;
    return DEFAULT_LANGUAGE;
  }

  function currentPack() {
    return packs[language] || packs[DEFAULT_LANGUAGE] || null;
  }

  function fallbackPack() {
    return packs[DEFAULT_LANGUAGE] || null;
  }

  function englishFallbackPack() {
    return packs.en || null;
  }

  function t(key, params = {}) {
    const source = String(key == null ? "" : key);
    const pack = currentPack();
    const fallback = fallbackPack();
    const englishFallback = language === DEFAULT_LANGUAGE ? null : englishFallbackPack();
    let value =
      (pack && pack.strings && pack.strings[source]) ||
      (englishFallback && englishFallback.strings && englishFallback.strings[source]) ||
      (fallback && fallback.strings && fallback.strings[source]) ||
      source;

    Object.entries(params || {}).forEach(([name, replacement]) => {
      value = value.replaceAll(`{${name}}`, String(replacement));
    });

    return value;
  }

  function setDocumentLanguage() {
    const pack = currentPack() || languageMeta(language);
    document.documentElement.lang = language;
    document.documentElement.dir = pack && pack.dir === "rtl" ? "rtl" : "ltr";
  }

  function exactKey(value) {
    const trimmed = String(value == null ? "" : value).trim();
    if (!trimmed) return null;

    const fallback = fallbackPack();
    if (fallback && fallback.strings && Object.prototype.hasOwnProperty.call(fallback.strings, trimmed)) {
      return trimmed;
    }

    const pack = currentPack();
    if (pack && pack.strings && Object.prototype.hasOwnProperty.call(pack.strings, trimmed)) {
      return trimmed;
    }

    return sourceKeyByValue.get(trimmed) || null;
  }

  function cachedAttrValueMatches(source, value) {
    const trimmed = String(value == null ? "" : value).trim();
    if (!source || !trimmed) return false;
    if (trimmed === source) return true;

    return Object.values(packs).some((pack) => {
      if (!pack || !pack.strings) return false;
      const translated = pack.strings[source];
      return translated != null && String(translated).trim() === trimmed;
    });
  }

  function preserveWhitespace(original, translated) {
    const prefix = String(original).match(/^\s*/)[0] || "";
    const suffix = String(original).match(/\s*$/)[0] || "";
    return `${prefix}${translated}${suffix}`;
  }

  function translateTextNode(node) {
    const current = node.nodeValue || "";
    const source = textSources.get(node) || exactKey(current);
    if (!source) return;

    textSources.set(node, source);
    const next = preserveWhitespace(current, t(source));
    if (node.nodeValue !== next) node.nodeValue = next;
  }

  function elementAttrSource(element, attr, value) {
    const trimmed = String(value == null ? "" : value).trim();
    let sources = attrSources.get(element);
    if (!sources) {
      sources = {};
      attrSources.set(element, sources);
    }

    if (!trimmed) {
      delete sources[attr];
      return null;
    }

    if (sources[attr] && cachedAttrValueMatches(sources[attr], value)) return sources[attr];
    const source = exactKey(value);
    if (source) sources[attr] = source;
    else delete sources[attr];
    return source;
  }

  function translateElement(element) {
    if (!element || SKIP_TAGS.has(element.tagName)) return;

    if (element.dataset && element.dataset.i18n) {
      const next = t(element.dataset.i18n);
      if (element.textContent !== next) element.textContent = next;
    }

    if (element.dataset) {
      TRANSLATED_ATTRS.forEach((attr) => {
        const datasetKey = `i18n${attr.replace(/(^|-)([a-z])/g, (_match, _sep, letter) => letter.toUpperCase())}`;
        const key = element.dataset[datasetKey];
        if (key) {
          const next = t(key);
          if (element.getAttribute(attr) !== next) element.setAttribute(attr, next);
        }
      });
    }

    TRANSLATED_ATTRS.forEach((attr) => {
      if (!element.hasAttribute(attr)) return;
      const value = element.getAttribute(attr);
      const source = elementAttrSource(element, attr, value);
      if (!source) return;
      const next = t(source);
      if (value !== next) element.setAttribute(attr, next);
    });
  }

  function translateTree(root = document.body) {
    if (!root || !fallbackPack()) return;

    if (root.nodeType === Node.TEXT_NODE) {
      translateTextNode(root);
      return;
    }

    if (root.nodeType !== Node.ELEMENT_NODE && root.nodeType !== Node.DOCUMENT_NODE) return;
    if (root.nodeType === Node.ELEMENT_NODE) translateElement(root);

    const walker = document.createTreeWalker(
      root,
      NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT,
      {
        acceptNode(node) {
          const parent = node.nodeType === Node.TEXT_NODE ? node.parentElement : node;
          if (parent && parent.closest("script,style,textarea,code,pre,svg")) {
            return NodeFilter.FILTER_REJECT;
          }
          return NodeFilter.FILTER_ACCEPT;
        }
      }
    );

    let node = walker.nextNode();
    while (node) {
      if (node.nodeType === Node.TEXT_NODE) translateTextNode(node);
      else translateElement(node);
      node = walker.nextNode();
    }
  }

  function scheduleTranslate(root) {
    if (pendingScan) return;
    pendingScan = true;
    window.requestAnimationFrame(() => {
      pendingScan = false;
      translateTree(root || document.body);
    });
  }

  function startObserver() {
    if (observer || !document.body) return;

    observer = new MutationObserver((mutations) => {
      for (const mutation of mutations) {
        if (mutation.type === "attributes") {
          translateElement(mutation.target);
          continue;
        }

        mutation.addedNodes.forEach((node) => scheduleTranslate(node));
      }
    });

    observer.observe(document.body, {
      childList: true,
      subtree: true,
      attributes: true,
      attributeFilter: TRANSLATED_ATTRS
    });
  }

  function stopObserver() {
    if (!observer) return;
    observer.disconnect();
    observer = null;
    pendingScan = false;
  }

  async function loadCatalog() {
    if (index) return index;
    const response = await fetch(INDEX_URL, { cache: "no-cache" });
    if (!response.ok) throw new Error(`i18n index ${response.status}`);
    index = await response.json();
    return index;
  }

  async function loadLanguagePack(code) {
    const normalized = normalizeLanguage(code);
    if (packs[normalized]) return packs[normalized];

    const response = await fetch(`/i18n/${normalized}.json`, { cache: "no-cache" });
    if (!response.ok) throw new Error(`i18n language ${normalized} ${response.status}`);
    const pack = await response.json();
    packs[normalized] = {
      ...languageMeta(normalized),
      ...pack,
      strings: pack.strings && typeof pack.strings === "object" ? pack.strings : {}
    };
    return packs[normalized];
  }

  function languageMeta(code) {
    return index && index.languages ? index.languages[code] || index.languages[DEFAULT_LANGUAGE] : null;
  }

  function rebuildSourceIndex() {
    sourceKeyByValue = new Map();

    [fallbackPack(), englishFallbackPack(), currentPack()].forEach((pack) => {
      if (!pack || !pack.strings) return;
      Object.entries(pack.strings).forEach(([key, value]) => {
        if (value == null || value === "") return;
        sourceKeyByValue.set(String(value).trim(), key);
      });
    });
  }

  async function serverLanguage() {
    try {
      const response = await fetch(CONFIG_URL, { credentials: "same-origin", cache: "no-cache" });
      if (!response.ok) return null;
      const data = await response.json();
      return data && data.language;
    } catch (_error) {
      return null;
    }
  }

  function queryLanguage() {
    const params = new URLSearchParams(window.location.search);
    return params.get("lang") || params.get("language");
  }

  function browserLanguage() {
    return (navigator.languages && navigator.languages[0]) || navigator.language || "";
  }

  function revealDocument() {
    const loader = document.getElementById("i18n-loader");
    if (loader) loader.hidden = true;
    document.documentElement.classList.remove("i18n-loading");
    document.documentElement.classList.add("i18n-ready");
  }

  async function setLanguage(nextLanguage, opts = {}) {
    await loadCatalog();
    const previousLanguage = language;
    language = normalizeLanguage(nextLanguage || DEFAULT_LANGUAGE);
    await loadLanguagePack(DEFAULT_LANGUAGE);
    if (DEFAULT_LANGUAGE !== "en") await loadLanguagePack("en");
    await loadLanguagePack(language);
    rebuildSourceIndex();

    if (opts.persist !== false) {
      try {
        window.localStorage.setItem(LANGUAGE_STORAGE_KEY, language);
      } catch (_error) {
        // localStorage can be disabled in embedded contexts.
      }
    }

    const shouldRender =
      opts.force === true ||
      previousLanguage !== language ||
      !document.documentElement.classList.contains("i18n-ready");

    if (!shouldRender) {
      setDocumentLanguage();
      return language;
    }

    const wasObserving = Boolean(observer);
    if (wasObserving) stopObserver();

    try {
      setDocumentLanguage();
      document.dispatchEvent(new CustomEvent("sesame:i18n", { detail: { language } }));
      translateTree(document.body);
    } finally {
      if (wasObserving) startObserver();
    }

    return language;
  }

  async function init() {
    if (readyPromise) return readyPromise;

    readyPromise = (async () => {
      try {
        await loadCatalog();
        await loadLanguagePack(DEFAULT_LANGUAGE);

        let stored = null;
        try {
          stored = window.localStorage.getItem(LANGUAGE_STORAGE_KEY);
        } catch (_error) {
          stored = null;
        }

        await setLanguage(
          queryLanguage() ||
            (await serverLanguage()) ||
            stored ||
            document.documentElement.lang ||
            browserLanguage() ||
            DEFAULT_LANGUAGE,
          { persist: false }
        );

        startObserver();
        return language;
      } finally {
        revealDocument();
      }
    })();

    return readyPromise;
  }

  window.SesameI18n = {
    init,
    setLanguage,
    t,
    translate: translateTree,
    language: () => language,
    locale: () => {
      const pack = currentPack();
      return (pack && pack.locale) || "ru-RU";
    },
    languages: () => (index && index.languages ? Object.keys(index.languages) : []),
    languageMeta: () => (index && index.languages ? index.languages : {})
  };

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", () => init().catch(() => {}), { once: true });
  } else {
    init().catch(() => {});
  }
})();
