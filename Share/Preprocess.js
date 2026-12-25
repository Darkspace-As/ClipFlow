// Runs on the active Safari page or in an isolated WebKit client world. Never on imported files.
var ExtensionPreprocessingJS = {
  run: function (args) {
    const result = { url: location.href, selection: String(window.getSelection() || "") }
    try {
      // Selection-only capture never clones the page or serializes its media.
      // The native receipt enforces the byte budget instead of silently truncating.
      if (args.selectionOnly === true) return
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
          // A prompt specifically inside the comment section is handled
          // separately by the parser. A security challenge stops the whole read.
          if (element.matches(".login-required") && element.closest(".link-comment,.section-comments")) continue
          const style = window.getComputedStyle(element)
          if (element.getClientRects().length > 0 && style.display !== "none" &&
              style.visibility !== "hidden" && style.visibility !== "collapse") {
            result.phase = "gate"
            return
          }
        }
      }
      const root = live.cloneNode(true)
      const article = args.checkArticle === true || /(^|\.)(xiaoheihe|heybox)\.cn$/i.test(location.hostname)
      // Pair the static lists before removing nodes. Preserve offscreen slides and
      // drop CSS-hidden replies, templates and suggestions from the shared markup.
      const source = live.querySelectorAll("*")
      const cloned = root.querySelectorAll("*")
      const publicFacts = new WeakSet()
      for (let i = 0; i < source.length; i++) {
        const element = source[i]
        if (!document.body.contains(element) || !root.contains(cloned[i])) continue
        if (article && element.matches(".recommend-list,.related-posts,.recommend-container,.related-recommend-card,.post__recommend,.recommended-posts,.com-game-card,.com-card-placeholder")) {
          cloned[i].remove()
          continue
        }
        const style = window.getComputedStyle(element)
        // A Yelp score is an inert numeric meta inside the visible rating.
        // Its enclosing header and all ancestors still undergo visibility checks.
        if (/^(www\.)?yelp\.com$/.test(location.hostname) && location.pathname.startsWith("/biz/") &&
            element.matches(".biz-page-header [itemprop=aggregateRating] meta[itemprop=ratingValue]") &&
            /^[0-5](?:\.[0-9]{1,2})?$/.test(element.content)) {
          publicFacts.add(cloned[i])
          continue
        }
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
      // A Maps static viewport can have an API key and a signature. It is
      // neither an image of the place nor part of the shared address.
      if (/^(?:www\.|maps\.)?google\.com$/.test(location.hostname) && location.pathname.startsWith("/maps/")) {
        root.querySelectorAll("meta[property='og:image'],meta[name='twitter:image']").forEach(n => n.remove())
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
      // The old listing places three public offer fields inside a purchase
      // form. Copy only their scalar values. Discard all controls, form state,
      // links and free text, even for an otherwise matching product.
      if (/^(www\.)?ebay\.com$/.test(location.hostname) && location.pathname.startsWith("/itm/")) {
        for (const form of root.querySelectorAll("#mainContent form")) {
          const facts = document.createElement("div")
          const prices = document.createElement("div")
          prices.id = "vi-mskumap-none"
          for (const [selector, rule] of [
            ["#vi-itm-cond[itemprop=itemCondition]", /^[\p{L}0-9 ()-]{1,50}$/u],
            ["#vi-mskumap-none #prcIsum[itemprop=price]", /^[0-9]{1,14}(?:\.[0-9]{1,6})?$/],
            ["#vi-mskumap-none [itemprop=priceCurrency]", /^[A-Z]{3}$/]
          ]) {
            const matches = form.querySelectorAll(selector)
            const field = matches[0]
            if (matches.length !== 1 || field.children.length || field.closest("[hidden],[aria-hidden=true],.hidden,.recommendations,[contenteditable]")) continue
            const prop = field.getAttribute("itemprop")
            const condition = prop === "itemCondition"
            const value = condition ? field.textContent.trim() : field.getAttribute("content")
            if (!value || !rule.test(value)) continue
            const scalar = document.createElement("span")
            scalar.setAttribute("itemprop",prop)
            if (condition) {
              scalar.id = "vi-itm-cond"
              scalar.textContent = value
              facts.appendChild(scalar)
            } else {
              if (prop === "price") scalar.id = "prcIsum"
              scalar.setAttribute("content",value)
              publicFacts.add(scalar)
              prices.appendChild(scalar)
            }
          }
          if (prices.children.length) facts.appendChild(prices)
          if (facts.children.length && !form.matches("[hidden],[aria-hidden=true],.hidden,.recommendations,[contenteditable]")) form.before(facts)
        }
      }
      root.querySelectorAll("head meta[name]").forEach(n => {
        if (/csrf|xsrf|token|nonce|session|authorization/i.test(n.name)) n.remove()
      })
      // Allow one kind of inert permalink hint, never request the endpoint.
      const pen = location.hostname === "codepen.io" && location.pathname.match(/^\/([\w-]+)\/(?:details|pen|full)\/([A-Za-z0-9]+)\/?$/)
      if (location.hostname === "codepen.io") {
        for (const hint of root.querySelectorAll("head link[rel=alternate][type='application/json+oembed']")) {
          try {
            const url = new URL(hint.getAttribute("href"))
            if (pen && url.origin === "https://codepen.io" && !url.username && !url.password && !url.hash &&
                url.pathname === "/api/oembed" && Array.from(url.searchParams).length === 2 &&
                url.searchParams.get("format") === "json" &&
                url.searchParams.get("url") === "https://codepen.io/" + pen[1] + "/pen/" + pen[2]) continue
          } catch (_) {}
          hint.remove()
        }
      }
      const update = location.hostname === "roadmap.trakt.tv" && /^\/changelog\/[a-z0-9-]+\/?$/.test(location.pathname)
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
          // Keep only visible post fields used for disambiguating the native
          // parser's target. Do not copy the component's arbitrary state.
          if (/^(www\.)?weibo\.com$/i.test(location.hostname) && location.pathname === "/ttarticle/p/show") {
            if (a.name === "node-type" && ["articleTitle","contentBody","maskContent"].includes(a.value)) continue
            if (a.name === "bjtimestamp" && n.matches(".authorinfo .time") && /^\d{10}$/.test(a.value)) continue
          }
          if (n.matches("shreddit-post") && ["author","created-timestamp","post-title"].includes(a.name)) continue
          if (a.name === "slot" && a.value === "text-body" && n.closest("shreddit-post")) continue
          if (n.matches(".card-wrap") && ["mid","data-mid"].includes(a.name) && /^\d{1,30}$/.test(a.value)) continue
          if (a.name === "data-click-id" && a.value === "text" && n.closest(".Post[id^=t3_]")) continue
          if (a.name === "data-photo-id" && n.matches(".video-detail,.photo-detail") && /^[A-Za-z0-9_-]{1,100}$/.test(a.value)) continue
          if (a.name === "data-timestamp" && n.matches(".project-published .js-format-timestamp") && /^\d{10}$/.test(a.value)) continue
          if (a.name === "data-locationid" && n.matches(".savesHover") && /^\d{1,20}$/.test(a.value)) continue
          if (a.name === "data-shot-id" && /^\d+$/.test(a.value) && n.matches(".shot-media-container")) continue
          if (pen && a.name === "type" && n.matches("head link[rel=alternate][type='application/json+oembed']")) continue
          if (update && (a.name === "data-pt-id" || a.name === "data-pt-entry-page") &&
              n.matches("article.pt-entry-page") && /^[a-f0-9]{24}$/.test(a.value) &&
              n.getAttribute("data-pt-id") === n.getAttribute("data-pt-entry-page")) continue
          if ((a.name === "data-automation" && ["aboutTheProperty","attraction-description"].includes(a.value)) ||
              (a.name === "data-test" && a.value === "post-description") ||
              (a.name === "data-test-id" && a.value === "post-content")) continue
          if (a.name === "data-buy-box-listing-unavailable") {
            n.setAttribute(a.name, "")
            continue
          }
          if (!keep.has(a.name) || (a.name === "content" && !publicFacts.has(n) && !n.matches("[itemprop=datePublished],[itemprop=url]") &&
              !/^(og:|article:|author|description)/i.test(n.name || n.getAttribute("property") || ""))) {
            n.removeAttribute(a.name)
          }
        }
      })
      if (article) {
        for (const thread of root.querySelectorAll(".link-comment,.section-comments")) {
          if (!thread.querySelector(".login-required") ||
              thread.querySelector(".tcaptcha-transform,.post-unavailable,.hb-article,.post__content,.image-text__content")) continue
          thread.remove()
          root.querySelector("body").setAttribute("data-clipflow-restricted","comments")
        }
      }
      // The mobile work number lives in inert JSON. Forward only the
      // number after matching the visible card. Never send the state, player,
      // share parameters or soundtrack to the extension.
      const work = /^(?:www\.)?kuaishou\.com$/.test(location.hostname)
        ? /^\/(?:short-video|photo)\/([\w-]{8,48})\/?$/.exec(location.pathname)
        : /^(?:v|kphm5nf3)\.m\.chenzhongtech\.com$/.test(location.hostname)
          && /^\/fw\/(?:photo|long-video)\/([\w-]{8,48})\/?$/.exec(location.pathname)
      if (work && root.querySelector(".work-info-bar .work-info")) {
        root.querySelectorAll("video,audio,source,track").forEach(n => n.remove())
        const cards = root.querySelectorAll(".work-info-bar .work-info")
        const state = Array.from(live.querySelectorAll("script:not([src])"))
          .filter(node => /^\s*window\.INIT_STATE\b/.test(node.textContent))
        if (cards.length === 1 && state.length === 1 && state[0].textContent.length <= 2097152 &&
            !live.querySelector(".error-content,.login-required,.tcaptcha-transform,.post-unavailable")) {
          const raw = state[0].textContent.trim()
          let entries = []
          if (/^window\.INIT_STATE\s*=/.test(raw)) {
            try {
              const data = JSON.parse(raw.replace(/^window\.INIT_STATE\s*=\s*/, "").replace(/;$/, ""))
              entries = Object.values(data).filter(v => v && v.photo)
            } catch { /* no verified identity */ }
          }
          const photo = entries.length === 1 && entries[0].result === 1 && entries[0].photo
          if (photo && photo.photoStatus === 0 && photo.photoType === "VIDEO" &&
              typeof photo.share_info === "string" && photo.share_info.length <= 4096 &&
              typeof photo.caption === "string" && photo.caption.length <= 16000) {
            const keys = new URLSearchParams(photo.share_info).getAll("photoId")
            const card = cards[0]
            if (keys.length === 1 && keys[0] === work[1] &&
                card.querySelector(".author .txt")?.textContent.trim() === photo.userName &&
                card.querySelector(".desc")?.textContent.replace(/\s/g, "") === photo.caption.replace(/\s/g, "")) {
              card.setAttribute("data-clipflow-work", keys[0])
            }
          }
        }
      }
      const limit = 5000000
      let html = root.innerHTML
      if (new Blob([html]).size <= limit) {
        result.html = html
      } else if (article && root.querySelector(".hb-article,.post__content,.image-text__content,.bbs-link-article-content")) {
        // Remove whole comment sections only. Never cut a string mid-paragraph
        // or relabel a truncated article as complete.
        let omitted = false
        for (const thread of root.querySelectorAll(".link-comment,.section-comments")) {
          if (thread.querySelector(".hb-article,.post__content,.image-text__content,.bbs-link-article-content")) continue
          thread.remove()
          omitted = true
        }
        if (omitted) {
          root.querySelector("body").setAttribute("data-clipflow-omitted","comments")
          html = root.innerHTML
          if (new Blob([html]).size <= limit) result.html = html
        }
      }
    } finally {
      args.completionFunction(result)
    }
  }
}
