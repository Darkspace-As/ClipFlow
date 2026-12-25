// Runs on the active Safari page or in an isolated WebKit client world. Never on imported files.
var ExtensionPreprocessingJS = {
  run: function (args) {
    const result = { url: location.href, selection: String(window.getSelection() || "").slice(0, 100000) }
    try {
      const live = document.documentElement
      // Only the app's explicit article capture polls. Safari's one-shot
      // operation keeps the URL and selected text even before the body exists.
      if (!live || !document.body || (args.checkArticle && document.readyState === "loading")) {
        result.phase = "loading"
        return
      }
      if (args.checkArticle) {
        const blocked = document.querySelectorAll(".tcaptcha-transform, iframe[src*='captcha'], .login-required, .post-unavailable")
        for (const element of blocked) {
          const style = window.getComputedStyle(element)
          if (element.getClientRects().length > 0 && style.display !== "none" &&
              style.visibility !== "hidden" && style.visibility !== "collapse") {
            result.phase = "gate"
            return
          }
        }
      }
      const root = live.cloneNode(true)
      // Pair the static lists before removing nodes. Preserve offscreen slides and
      // drop CSS-hidden replies, templates and suggestions from the shared markup.
      const source = live.querySelectorAll("*")
      const cloned = root.querySelectorAll("*")
      for (let i = 0; i < source.length; i++) {
        const element = source[i]
        if (!document.body.contains(element) || !root.contains(cloned[i])) continue
        const style = window.getComputedStyle(element)
        if (style.display === "none" || style.visibility === "hidden" || style.visibility === "collapse") {
          cloned[i].remove()
        } else if (element.matches(".link-section-user .link-data__time") &&
                   /^\d{4}[-/.年]\d{1,2}[-/.月]\d{1,2}日?\s+\d{1,2}:\d{2}(:\d{2})?$/.test(element.title)) {
          cloned[i].setAttribute("data-published-at",element.title)
        } else if (element.tagName === "IMG" && /^https?:/i.test(element.currentSrc) &&
                   !element.hasAttribute("data-src") && !element.hasAttribute("data-lazy-src")) {
          cloned[i].setAttribute("data-src", element.currentSrc)
        }
      }
      // Some image posts use pre-wrapped text nodes instead of paragraph tags.
      // Split lines after walking the paired lists. Never parse text as markup.
      root.querySelectorAll(".image-text__content, .hb-article, .bbs-link-article-content, .post__content").forEach(body => {
        if (body.parentElement?.closest(".hb-article, .bbs-link-article-content, .post__content")) return
        const walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT)
        const lines = []
        while (walker.nextNode()) {
          const node = walker.currentNode
          if (node.data.includes("\n") && node.data.trim() && !node.parentElement.closest("pre,code,script,style")) {
            lines.push(node)
          }
        }
        for (const node of lines) {
          const fragment = document.createDocumentFragment()
          node.data.split(/\r?\n/).forEach((part, index) => {
            if (index) fragment.appendChild(document.createElement("br"))
            fragment.appendChild(document.createTextNode(part))
          })
          node.replaceWith(fragment)
        }
      })
      root.querySelectorAll("script,style,iframe,noscript,object,embed,input,textarea,select,form,template,[hidden],[aria-hidden=true],[contenteditable]").forEach(n => n.remove())
      const keep = new Set(["name","property","content","rel","href","src","alt","poster","id","class","role","datetime","itemprop",
        "data-id","data-comment-id","data-parent-id","data-comment-body","data-author-id","data-comment-count",
        "aria-label","aria-disabled","aria-busy","aria-expanded","disabled",
        "data-likes","data-replies","data-src","data-original","data-lazy-src","data-testid","data-e2e","data-ad-preview",
        "data-published-at","data-root-comment-id","data-parent-reply-id","data-target-reply-id","data-aweme-id","data-note-id","data-feed-id","data-link-id","data-reply-id","data-reply-to","data-target-comment-id","data-root-reply-id","itemid"])
      root.querySelectorAll("*").forEach(n => {
        // Stripping a handler must never turn a script-dependent control
        // into a trusted next-page link in the native comment collector.
        if (n.matches("a[onclick]")) n.setAttribute("aria-disabled","true")
        if (n.matches("a[title]:not([aria-label])") && /^(下一页|下一页评论|更多评论|加载更多评论|下一页回复)$/.test(n.title)) {
          n.setAttribute("aria-label",n.title)
        }
        for (const a of Array.from(n.attributes)) {
          if (!keep.has(a.name) || (a.name === "content" && !n.matches("[itemprop=datePublished],[itemprop=url]") &&
              !/^(og:|article:|author|description)/i.test(n.name || n.getAttribute("property") || ""))) {
            n.removeAttribute(a.name)
          }
        }
      })
      const html = root.innerHTML
      if (new Blob([html]).size <= 5000000) result.html = html
    } finally {
      args.completionFunction(result)
    }
  }
}
