import Foundation
import SwiftUI
import WebKit

// MARK: - Injected DOM Bridge Script (Reads Real Signed-In X / Reddit Feeds in WKWebView)

enum WristDOMBridgeScript {
    static let messageHandlerName = "wristBridge"

    static var source: String {
        let isMicroblogJS = AppBrand.isMicroblog ? "true" : "false"
        return """
        (function() {
          if (window.__wristBridgeInstalled) return;
          window.__wristBridgeInstalled = true;
          const IS_X = \(isMicroblogJS);

          function postNative(payload) {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(messageHandlerName)) {
                window.webkit.messageHandlers.\(messageHandlerName).postMessage(payload);
              }
            } catch (e) {}
          }

          function decodeHTML(s) {
            if (!s) return "";
            return String(s).replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;/g, "'").trim();
          }

          function parseCompactCount(raw) {
            if (raw === null || raw === undefined) return 0;
            const cleaned = String(raw).replace(/,/g, "").trim().toUpperCase();
            if (!cleaned) return 0;
            const m = cleaned.match(/(-?[0-9]+(?:\\.[0-9]+)?)\\s*([KMB])?/);
            if (!m) return 0;
            let n = parseFloat(m[1]);
            if (isNaN(n)) return 0;
            if (m[2] === "K") n *= 1000;
            else if (m[2] === "M") n *= 1000000;
            else if (m[2] === "B") n *= 1000000000;
            return Math.round(n);
          }

          function isValidHTTP(u) {
            return typeof u === "string" && /^https?:\\/\\//i.test(u) && !u.startsWith("blob:");
          }

          function isJunkImg(u) {
            if (!isValidHTTP(u)) return true;
            const l = u.toLowerCase();
            return l.includes("emoji") || l.includes("profile_images") || l.includes("avatar") || l.includes("snoovatar") || l.includes("styles.redditmedia.com") || l.includes("award_images") || l.includes("1x1") || l.endsWith(".svg") || l.endsWith(".ico");
          }

          function relTimeFromISO(iso) {
            if (!iso) return "";
            const d = new Date(iso);
            if (isNaN(d.getTime())) return "";
            const sec = Math.max(0, Math.floor((Date.now() - d.getTime()) / 1000));
            if (sec < 60) return "now";
            if (sec < 3600) return Math.floor(sec / 60) + "m";
            if (sec < 86400) return Math.floor(sec / 3600) + "h";
            if (sec < 604800) return Math.floor(sec / 86400) + "d";
            return Math.floor(sec / 604800) + "w";
          }

          function detectIdentity() {
            if (IS_X) {
              let handle = "";
              let displayName = "";
              const profLink = document.querySelector('a[data-testid="AppTabBar_Profile_Link"]');
              if (profLink && profLink.getAttribute("href")) {
                const seg = profLink.getAttribute("href").replace(/^\\//, "").split("/")[0];
                if (seg && !["home","explore","notifications","messages","i","search","login","compose"].includes(seg.toLowerCase())) {
                  handle = "@" + seg;
                }
              }
              const acctBtn = document.querySelector('[data-testid="SideNav_AccountSwitcher_Button"]');
              if (acctBtn) {
                const txt = (acctBtn.innerText || "").split("\\n").map(s => s.trim()).filter(Boolean);
                for (const line of txt) {
                  if (line.startsWith("@") && !handle) handle = line;
                  else if (!displayName && !line.startsWith("@")) displayName = line;
                }
              }
              const onLogin = /\\/i\\/flow\\/login|\\/login/i.test(location.pathname);
              const signedIn = Boolean(handle) || (!onLogin && Boolean(document.querySelector('[data-testid="SideNav_NewTweet_Button"], [data-testid="AppTabBar_Home_Link"], [data-testid="tweetButtonInline"]')));
              return { signedIn: signedIn, handle: handle, displayName: displayName || handle.replace(/^@/, "") };
            } else {
              let username = "";
              const bad = new Set(["me","deleted","removed","automoderator","anonymous"]);
              const userLinks = document.querySelectorAll('header a[href*="/user/"], shreddit-header a[href*="/user/"], faceplate-tracker a[href*="/user/"], #header .user a[href*="/user/"], nav a[href*="/user/"]');
              for (const a of userLinks) {
                const m = (a.getAttribute("href") || "").match(/\\/user\\/([A-Za-z0-9_-]+)/);
                if (m && !bad.has(m[1].toLowerCase())) { username = m[1]; break; }
              }
              if (!username) {
                const appEl = document.querySelector("shreddit-app");
                if (appEl) {
                  const u = appEl.getAttribute("user-name") || appEl.getAttribute("username") || "";
                  if (u && !bad.has(u.toLowerCase())) username = u;
                }
              }
              if (!username) {
                const avatarBtn = document.querySelector('[id*="expand-user-drawer"], button[aria-label*="profile" i], [data-testid="user-drawer-button"]');
                if (avatarBtn) {
                  const label = avatarBtn.getAttribute("aria-label") || "";
                  const m = label.match(/u\\/([A-Za-z0-9_-]+)/i);
                  if (m && !bad.has(m[1].toLowerCase())) username = m[1];
                }
              }
              const hasUserDrawer = Boolean(document.querySelector('[id*="expand-user-drawer"], [data-testid="user-drawer-button"], form.logout, a[href="/submit"]'));
              const onLogin = /\\/login|\\/register/i.test(location.pathname);
              const signedIn = Boolean(username) || (!onLogin && hasUserDrawer);
              return { signedIn: signedIn, handle: username ? ("u/" + username) : "", displayName: username };
            }
          }

          function extractXPosts() {
            const articles = Array.from(document.querySelectorAll('article[data-testid="tweet"]'));
            const out = [];
            const seen = new Set();
            for (const art of articles) {
              if (out.length >= 30) break;
              // Skip promoted ads
              const spans = art.querySelectorAll("span");
              let isAd = false;
              for (const sp of spans) {
                if ((sp.textContent || "").trim() === "Ad" && !sp.closest('[data-testid="tweetText"]')) { isAd = true; break; }
              }
              if (isAd) continue;

              // Status link + ID
              let statusHref = "";
              let timeEl = art.querySelector("time");
              if (timeEl && timeEl.closest("a")) {
                statusHref = timeEl.closest("a").getAttribute("href") || "";
              }
              if (!statusHref) {
                const link = art.querySelector('a[href*="/status/"]');
                if (link) statusHref = link.getAttribute("href") || "";
              }
              const idMatch = statusHref.match(/\\/status\\/([0-9]+)/);
              const tweetId = idMatch ? idMatch[1] : "";
              if (!tweetId || seen.has(tweetId)) continue;
              seen.add(tweetId);

              const webURL = statusHref.startsWith("http") ? statusHref : ("https://x.com" + statusHref);

              // Author & handle
              let author = "";
              let handle = "";
              const userBlock = art.querySelector('[data-testid="User-Name"]');
              if (userBlock) {
                const parts = (userBlock.innerText || "").split("\\n").map(s => s.trim()).filter(Boolean);
                for (const p of parts) {
                  if (p.startsWith("@") && !handle) handle = p;
                  else if (!author && p !== "·" && !p.startsWith("@")) author = p;
                }
              }
              if (!handle) {
                const hm = statusHref.match(/^\\/([A-Za-z0-9_]+)\\/status\\//);
                if (hm) handle = "@" + hm[1];
              }
              if (!author) author = handle.replace(/^@/, "") || "X User";

              const isVerified = Boolean(art.querySelector('svg[data-testid="icon-verified"]'));
              const relativeTime = (timeEl && (timeEl.textContent || "").trim()) || relTimeFromISO(timeEl ? timeEl.getAttribute("datetime") : "");

              // Text
              const textEl = art.querySelector('[data-testid="tweetText"]');
              let body = textEl ? (textEl.innerText || "").trim() : "";

              // Images & video poster
              const images = [];
              const photoImgs = art.querySelectorAll('[data-testid="tweetPhoto"] img[src], [data-testid="card.layoutLarge.media"] img[src], [data-testid="card.layoutSmall.media"] img[src]');
              for (const img of photoImgs) {
                let src = decodeHTML(img.getAttribute("src") || "");
                if (isJunkImg(src)) continue;
                if (src.includes("pbs.twimg.com/media/")) {
                  src = src.replace(/name=[a-zA-Z0-9_]+/, "name=medium");
                }
                if (!images.includes(src)) images.push(src);
              }
              let videoURL = "";
              const vid = art.querySelector('[data-testid="videoComponent"] video, video');
              if (vid) {
                const poster = decodeHTML(vid.getAttribute("poster") || "");
                if (isValidHTTP(poster) && !images.includes(poster)) images.push(poster);
                const src = decodeHTML(vid.getAttribute("src") || (vid.querySelector("source") ? vid.querySelector("source").getAttribute("src") : "") || "");
                if (isValidHTTP(src)) videoURL = src;
              }
              if (!body && images.length === 0 && !videoURL) continue;

              const replyBtn = art.querySelector('[data-testid="reply"]');
              const rtBtn = art.querySelector('[data-testid="retweet"], [data-testid="unretweet"]');
              const likeBtn = art.querySelector('[data-testid="like"], [data-testid="unlike"]');
              const bmBtn = art.querySelector('[data-testid="removeBookmark"]');
              const socialCtx = art.querySelector('[data-testid="socialContext"]');
              const isRepostItem = Boolean(socialCtx && /repost|retweet/i.test(socialCtx.innerText || ""));

              out.push({
                id: "x_" + tweetId,
                author: author,
                handle: handle || ("@" + author),
                isVerified: isVerified,
                relativeTime: relativeTime || "now",
                title: "",
                body: body,
                images: images.slice(0, 4),
                videoURL: videoURL,
                webURL: webURL,
                likeCount: parseCompactCount(likeBtn ? (likeBtn.innerText || likeBtn.getAttribute("aria-label")) : 0),
                commentCount: parseCompactCount(replyBtn ? (replyBtn.innerText || replyBtn.getAttribute("aria-label")) : 0),
                repostCount: parseCompactCount(rtBtn ? (rtBtn.innerText || rtBtn.getAttribute("aria-label")) : 0),
                isLiked: Boolean(art.querySelector('[data-testid="unlike"]')),
                isReposted: Boolean(art.querySelector('[data-testid="unretweet"]')),
                isBookmarked: Boolean(bmBtn),
                isRepostItem: isRepostItem,
                isNSFW: false,
                isSpoiler: false
              });
            }
            return out;
          }

          function extractRedditPosts() {
            const out = [];
            const seen = new Set();

            // 1) Modern Reddit (<shreddit-post>)
            const shPosts = Array.from(document.querySelectorAll("shreddit-post"));
            for (const el of shPosts) {
              if (out.length >= 30) break;
              if (el.closest("shreddit-ad-post") || el.hasAttribute("promoted")) continue;
              const perm = el.getAttribute("permalink") || "";
              const pid = el.getAttribute("id") || perm;
              if (!pid || seen.has(pid)) continue;
              seen.add(pid);

              const title = decodeHTML(el.getAttribute("post-title") || (el.querySelector('[slot="title"], h1, a[slot="full-post-link"]') ? el.querySelector('[slot="title"], h1, a[slot="full-post-link"]').textContent : "") || "");
              const authorRaw = decodeHTML(el.getAttribute("author") || "redditor");
              const sub = decodeHTML(el.getAttribute("subreddit-prefixed-name") || (el.getAttribute("subreddit-name") ? ("r/" + el.getAttribute("subreddit-name")) : ""));
              const score = parseCompactCount(el.getAttribute("score"));
              const commentCount = parseCompactCount(el.getAttribute("comment-count"));
              const created = el.getAttribute("created-timestamp") || "";
              const webURL = perm.startsWith("http") ? perm : ("https://www.reddit.com" + (perm.startsWith("/") ? perm : ("/" + perm)));
              const contentHref = decodeHTML(el.getAttribute("content-href") || "");
              const voteState = (el.getAttribute("vote-state") || "").toUpperCase();

              const bodyEl = el.querySelector('[slot="text-body"]');
              const body = bodyEl ? (bodyEl.innerText || "").trim() : "";

              const images = [];
              const addImg = (raw) => {
                const u = decodeHTML(raw);
                if (!isJunkImg(u) && !images.includes(u)) images.push(u);
              };
              if (/\\.(jpg|jpeg|png|webp|gif)(\\?|$)/i.test(contentHref)) addImg(contentHref);
              for (const img of el.querySelectorAll('img[src], faceplate-img[src]')) {
                if (img.closest('[slot="credit-bar"], [slot="authorName"], shreddit-comment')) continue;
                const s = img.getAttribute("src") || "";
                if (s.includes("redd.it") || s.includes("imgur.com") || s.includes("redditmedia.com")) addImg(s);
              }
              let videoURL = "";
              const player = el.querySelector("shreddit-player, shreddit-player-2");
              if (player) {
                const pSrc = decodeHTML(player.getAttribute("src") || "");
                if (isValidHTTP(pSrc)) videoURL = pSrc;
                const poster = decodeHTML(player.getAttribute("poster") || "");
                if (isValidHTTP(poster)) addImg(poster);
                const pkg = player.getAttribute("packaged-media-json");
                if (!videoURL && pkg) {
                  try {
                    const parsed = JSON.parse(pkg);
                    const mp4s = parsed && parsed.playbackMp4s && parsed.playbackMp4s.permutations;
                    if (Array.isArray(mp4s) && mp4s.length > 0 && mp4s[0].source && isValidHTTP(mp4s[0].source.url)) {
                      videoURL = mp4s[0].source.url;
                    }
                  } catch (e) {}
                }
              }
              if (!videoURL) {
                const v = el.querySelector("video source[src], video[src]");
                if (v && isValidHTTP(v.getAttribute("src") || "")) videoURL = decodeHTML(v.getAttribute("src"));
              }
              let extURL = "";
              let extDomain = "";
              if (isValidHTTP(contentHref) && !contentHref.includes("reddit.com") && !contentHref.includes("i.redd.it") && !contentHref.includes("v.redd.it")) {
                extURL = contentHref;
                try { extDomain = new URL(contentHref).hostname.replace(/^www\\./, ""); } catch (e) {}
              }
              const flairEl = el.querySelector("shreddit-post-flair");
              const flair = flairEl ? (flairEl.innerText || "").trim() : "";

              if (!title && !body) continue;
              out.push({
                id: "rd_" + pid,
                author: authorRaw,
                handle: authorRaw.startsWith("u/") ? authorRaw : ("u/" + authorRaw),
                community: sub,
                isVerified: false,
                relativeTime: relTimeFromISO(created) || "now",
                title: title,
                body: body,
                images: images.slice(0, 4),
                videoURL: videoURL,
                externalLinkURL: extURL,
                externalLinkDomain: extDomain,
                flairText: flair,
                webURL: webURL,
                likeCount: score,
                commentCount: commentCount,
                repostCount: 0,
                isLiked: voteState === "UP",
                isDownvoted: voteState === "DOWN",
                isReposted: false,
                isBookmarked: false,
                isRepostItem: false,
                isNSFW: el.hasAttribute("nsfw"),
                isSpoiler: el.hasAttribute("spoiler")
              });
            }

            // 2) Reddit Search results fallback (/search/)
            if (out.length === 0) {
              const units = Array.from(document.querySelectorAll('search-telemetry-tracker[data-testid="search-sdui-post"], [data-testid="post-unit"], faceplate-tracker[source="search"]'));
              for (const u of units) {
                if (out.length >= 25) break;
                const link = u.querySelector('a[data-testid="post-title"], a[href*="/comments/"]');
                if (!link) continue;
                const href = link.getAttribute("href") || "";
                if (!href.includes("/comments/")) continue;
                const webURL = href.startsWith("http") ? href : ("https://www.reddit.com" + href);
                if (seen.has(webURL)) continue;
                seen.add(webURL);
                const title = (link.textContent || "").trim();
                if (!title) continue;
                const subLink = u.querySelector('a[href*="/r/"]');
                const subM = subLink ? (subLink.getAttribute("href") || "").match(/\\/r\\/([A-Za-z0-9_]+)/) : null;
                const img = u.querySelector("img[src]");
                const imgs = [];
                if (img && !isJunkImg(img.getAttribute("src") || "")) imgs.push(decodeHTML(img.getAttribute("src")));
                out.push({
                  id: "rds_" + seen.size + "_" + webURL.slice(-16),
                  author: "reddit",
                  handle: "reddit",
                  community: subM ? ("r/" + subM[1]) : "",
                  isVerified: false,
                  relativeTime: "",
                  title: title,
                  body: "",
                  images: imgs,
                  videoURL: "",
                  webURL: webURL,
                  likeCount: 0,
                  commentCount: 0,
                  repostCount: 0,
                  isLiked: false,
                  isDownvoted: false,
                  isReposted: false,
                  isBookmarked: false,
                  isRepostItem: false,
                  isNSFW: false,
                  isSpoiler: false
                });
              }
            }

            // 3) old.reddit.com fallback
            if (out.length === 0) {
              const things = Array.from(document.querySelectorAll(".thing.link:not(.promoted)"));
              for (const t of things) {
                if (out.length >= 30) break;
                const pid = t.getAttribute("data-fullname") || t.getAttribute("data-permalink") || "";
                if (!pid || seen.has(pid)) continue;
                seen.add(pid);
                const titleEl = t.querySelector("a.title");
                const title = titleEl ? (titleEl.textContent || "").trim() : "";
                if (!title) continue;
                const author = t.getAttribute("data-author") || "redditor";
                const sub = t.getAttribute("data-subreddit-prefixed") || "";
                const perm = t.getAttribute("data-permalink") || "";
                const dataURL = decodeHTML(t.getAttribute("data-url") || "");
                const score = parseCompactCount(t.getAttribute("data-score"));
                const cCount = parseCompactCount(t.getAttribute("data-comments-count"));
                const imgs = [];
                if (/\\.(jpg|jpeg|png|webp|gif)(\\?|$)/i.test(dataURL)) imgs.push(dataURL);
                else {
                  const thumb = t.querySelector("a.thumbnail img[src]");
                  if (thumb && isValidHTTP(thumb.getAttribute("src") || "")) imgs.push(decodeHTML(thumb.getAttribute("src")));
                }
                out.push({
                  id: "rd_" + pid,
                  author: author,
                  handle: "u/" + author,
                  community: sub,
                  isVerified: false,
                  relativeTime: "",
                  title: title,
                  body: "",
                  images: imgs,
                  videoURL: "",
                  webURL: perm.startsWith("http") ? perm : ("https://www.reddit.com" + perm),
                  likeCount: score,
                  commentCount: cCount,
                  repostCount: 0,
                  isLiked: t.classList.contains("likes"),
                  isDownvoted: t.classList.contains("dislikes"),
                  isReposted: false,
                  isBookmarked: false,
                  isRepostItem: false,
                  isNSFW: t.getAttribute("data-nsfw") === "true",
                  isSpoiler: t.getAttribute("data-spoiler") === "true"
                });
              }
            }

            return out;
          }

          window.__wristExtractFeed = function() {
            const identity = detectIdentity();
            const posts = IS_X ? extractXPosts() : extractRedditPosts();
            return { identity: identity, url: location.href, posts: posts };
          };

          window.__wristExtractComments = function(focalURL) {
            const out = [];
            if (IS_X) {
              const articles = Array.from(document.querySelectorAll('article[data-testid="tweet"]'));
              const focalIdMatch = (focalURL || location.href).match(/\\/status\\/([0-9]+)/);
              const focalId = focalIdMatch ? focalIdMatch[1] : "";
              let passedFocal = !focalId;
              for (const art of articles) {
                if (out.length >= 25) break;
                const link = art.querySelector('a[href*="/status/"]');
                const href = link ? (link.getAttribute("href") || "") : "";
                const idM = href.match(/\\/status\\/([0-9]+)/);
                const cid = idM ? idM[1] : ("c_" + out.length);
                if (focalId && cid === focalId) { passedFocal = true; continue; }
                if (!passedFocal) continue;
                const textEl = art.querySelector('[data-testid="tweetText"]');
                const text = textEl ? (textEl.innerText || "").trim() : "";
                if (!text) continue;
                const userBlock = art.querySelector('[data-testid="User-Name"]');
                let author = "User", handle = "";
                if (userBlock) {
                  const parts = (userBlock.innerText || "").split("\\n").map(s => s.trim()).filter(Boolean);
                  for (const p of parts) {
                    if (p.startsWith("@") && !handle) handle = p;
                    else if (author === "User" && p !== "·" && !p.startsWith("@")) author = p;
                  }
                }
                const likeBtn = art.querySelector('[data-testid="like"], [data-testid="unlike"]');
                const timeEl = art.querySelector("time");
                out.push({
                  id: "xc_" + cid,
                  author: author,
                  handle: handle || ("@" + author),
                  text: text,
                  relativeTime: (timeEl && (timeEl.textContent || "").trim()) || "now",
                  score: parseCompactCount(likeBtn ? likeBtn.innerText : 0),
                  depth: 0
                });
              }
            } else {
              const comments = Array.from(document.querySelectorAll("shreddit-comment"));
              for (const c of comments) {
                if (out.length >= 30) break;
                const bodyCandidates = c.querySelectorAll('[slot="comment"]');
                let text = "";
                for (const bc of bodyCandidates) {
                  if (bc.closest("shreddit-comment") === c) {
                    text = (bc.innerText || "").trim();
                    break;
                  }
                }
                if (!text) continue;
                const author = decodeHTML(c.getAttribute("author") || "redditor");
                const depth = Math.min(4, Math.max(0, parseInt(c.getAttribute("depth") || "0", 10) || 0));
                const score = parseCompactCount(c.getAttribute("score"));
                const cid = c.getAttribute("thingid") || ("rc_" + out.length);
                const created = c.getAttribute("created") || "";
                out.push({
                  id: cid,
                  author: author,
                  handle: "u/" + author,
                  text: text,
                  relativeTime: relTimeFromISO(created) || "now",
                  score: score,
                  depth: depth
                });
              }
              if (out.length === 0) {
                const oldComments = Array.from(document.querySelectorAll(".commentarea .thing.comment"));
                for (const c of oldComments) {
                  if (out.length >= 25) break;
                  const md = c.querySelector(".entry .md");
                  const text = md ? (md.innerText || "").trim() : "";
                  if (!text) continue;
                  const author = c.getAttribute("data-author") || "redditor";
                  out.push({
                    id: c.getAttribute("data-fullname") || ("rc_" + out.length),
                    author: author,
                    handle: "u/" + author,
                    text: text,
                    relativeTime: "",
                    score: parseCompactCount(c.querySelector(".score.unvoted") ? c.querySelector(".score.unvoted").textContent : 0),
                    depth: 0
                  });
                }
              }
            }
            return out;
          };

          window.__wristSwitchXTab = function(target) {
            if (!IS_X) return false;
            const wanted = String(target || "").toLowerCase();
            const tabs = Array.from(document.querySelectorAll('[role="tab"]'));
            for (const tab of tabs) {
              const txt = (tab.innerText || "").trim().toLowerCase();
              if ((wanted.includes("following") && txt === "following") || (wanted.includes("foryou") && txt === "for you")) {
                if (tab.getAttribute("aria-selected") !== "true") tab.click();
                return true;
              }
            }
            return false;
          };

          window.__wristPerformAction = function(action, postURL, text) {
            if (IS_X) {
              const idM = (postURL || "").match(/\\/status\\/([0-9]+)/);
              const targetId = idM ? idM[1] : "";
              const articles = Array.from(document.querySelectorAll('article[data-testid="tweet"]'));
              let target = articles.find(a => targetId && a.querySelector('a[href*="/status/' + targetId + '"]')) || articles[0];
              if (!target) return { ok: false, message: "Post not visible in X session" };
              if (action === "like") {
                const btn = target.querySelector('[data-testid="like"]');
                if (btn) { btn.click(); return { ok: true }; }
                if (target.querySelector('[data-testid="unlike"]')) return { ok: true };
              } else if (action === "unlike") {
                const btn = target.querySelector('[data-testid="unlike"]');
                if (btn) { btn.click(); return { ok: true }; }
                if (target.querySelector('[data-testid="like"]')) return { ok: true };
              } else if (action === "repost") {
                const btn = target.querySelector('[data-testid="retweet"], [data-testid="unretweet"]');
                if (btn) {
                  btn.click();
                  setTimeout(() => {
                    const confirm = document.querySelector('[data-testid="retweetConfirm"], [data-testid="unretweetConfirm"]');
                    if (confirm) confirm.click();
                  }, 300);
                  return { ok: true };
                }
              } else if (action === "bookmark") {
                const btn = target.querySelector('[data-testid="bookmark"], [data-testid="removeBookmark"]');
                if (btn) { btn.click(); return { ok: true }; }
              }
              return { ok: false, message: "Action button not found" };
            } else {
              const post = document.querySelector("shreddit-post");
              if (!post) return { ok: false, message: "Post not visible in Reddit session" };
              const root = post.shadowRoot || post;
              if (action === "like" || action === "unlike") {
                const btn = root.querySelector('button[upvote], button[aria-label*="upvote" i]');
                if (btn) { btn.click(); return { ok: true }; }
              } else if (action === "downvote") {
                const btn = root.querySelector('button[downvote], button[aria-label*="downvote" i]');
                if (btn) { btn.click(); return { ok: true }; }
              }
              return { ok: false, message: "Sign in on iPhone to complete action" };
            }
          };

          let lastSentSig = "";
          let timer = null;
          function emitSnapshot(force) {
            const snap = window.__wristExtractFeed();
            const sig = JSON.stringify({
              s: snap.identity.signedIn,
              h: snap.identity.handle,
              u: location.pathname,
              ids: snap.posts.slice(0, 12).map(p => p.id + ":" + p.likeCount + ":" + (p.isLiked ? 1 : 0))
            });
            if (!force && sig === lastSentSig) return;
            lastSentSig = sig;
            postNative({ type: "snapshot", identity: snap.identity, url: snap.url, posts: snap.posts });
          }

          function scheduleEmit() {
            if (timer) clearTimeout(timer);
            timer = setTimeout(() => emitSnapshot(false), 950);
          }

          const obs = new MutationObserver(scheduleEmit);
          if (document.body) {
            obs.observe(document.body, { childList: true, subtree: true });
          }
          window.addEventListener("scroll", scheduleEmit, { passive: true });
          setTimeout(() => emitSnapshot(true), 1200);
          setTimeout(() => emitSnapshot(false), 3200);
        })();
        """
    }
}

// MARK: - Structured Payload Parser

enum WatchBridgeParser {
    private static let palette = ["1d9bf0", "ff4500", "a855f7", "22c55e", "ec4899", "f59e0b", "06b6d4"]

    static func parsePosts(from rawArray: [[String: Any]]) -> [SocialPost] {
        var seen = Set<String>()
        var result: [SocialPost] = []
        for dict in rawArray {
            guard let id = (dict["id"] as? String)?.trimmed, !id.isEmpty, seen.insert(id).inserted else { continue }
            let author = ((dict["author"] as? String)?.trimmed).flatMap { $0.isEmpty ? nil : $0 } ?? AppBrand.platformName
            let handle = ((dict["handle"] as? String)?.trimmed).flatMap { $0.isEmpty ? nil : $0 } ?? author
            let titleRaw = (dict["title"] as? String)?.trimmed
            let title = (titleRaw?.isEmpty == false) ? titleRaw : nil
            let body = (dict["body"] as? String)?.trimmed ?? ""
            let images = (dict["images"] as? [String] ?? []).filter { $0.lowercased().hasPrefix("http") }
            let videoRaw = (dict["videoURL"] as? String)?.trimmed
            let videoURL = (videoRaw?.lowercased().hasPrefix("http") == true) ? videoRaw : nil
            let webURL = ((dict["webURL"] as? String)?.trimmed).flatMap { $0.lowercased().hasPrefix("http") ? $0 : nil } ?? AppBrand.primaryWebURLString
            let communityRaw = (dict["community"] as? String)?.trimmed
            let community = (communityRaw?.isEmpty == false) ? communityRaw : nil
            let extURLRaw = (dict["externalLinkURL"] as? String)?.trimmed
            let extURL = (extURLRaw?.lowercased().hasPrefix("http") == true) ? extURLRaw : nil
            let extDomRaw = (dict["externalLinkDomain"] as? String)?.trimmed
            let extDom = (extDomRaw?.isEmpty == false) ? extDomRaw : nil
            let flairRaw = (dict["flairText"] as? String)?.trimmed
            let flair = (flairRaw?.isEmpty == false) ? flairRaw : nil

            let initialsSource = author.replacingOccurrences(of: "u/", with: "").replacingOccurrences(of: "@", with: "")
            let initials = String(initialsSource.prefix(2)).uppercased()
            let colorIdx = abs(author.hashValue) % palette.count

            let post = SocialPost(
                id: id,
                author: author,
                handle: handle,
                isVerified: dict["isVerified"] as? Bool ?? false,
                avatarInitials: initials.isEmpty ? "W" : initials,
                avatarColorHex: palette[colorIdx],
                community: community,
                relativeTime: ((dict["relativeTime"] as? String)?.trimmed).flatMap { $0.isEmpty ? nil : $0 } ?? "now",
                title: title,
                body: body,
                imageURLString: images.first,
                mediaGalleryURLStrings: images,
                videoURLString: videoURL,
                externalLinkURLString: extURL,
                externalLinkDomain: extDom,
                flairText: flair,
                isSpoiler: dict["isSpoiler"] as? Bool ?? false,
                isNSFW: dict["isNSFW"] as? Bool ?? false,
                webURLString: webURL,
                likeCount: intValue(dict["likeCount"]),
                commentCount: intValue(dict["commentCount"]),
                repostCount: intValue(dict["repostCount"]),
                isLiked: dict["isLiked"] as? Bool ?? false,
                isDownvoted: dict["isDownvoted"] as? Bool ?? false,
                isReposted: dict["isReposted"] as? Bool ?? false,
                isBookmarked: dict["isBookmarked"] as? Bool ?? false,
                isRepostItem: dict["isRepostItem"] as? Bool ?? false
            )
            result.append(post)
        }
        return result
    }

    static func parseComments(from rawArray: [[String: Any]]) -> [SocialComment] {
        var result: [SocialComment] = []
        for dict in rawArray {
            let text = (dict["text"] as? String)?.trimmed ?? ""
            guard !text.isEmpty else { continue }
            let id = ((dict["id"] as? String)?.trimmed).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString
            let author = ((dict["author"] as? String)?.trimmed).flatMap { $0.isEmpty ? nil : $0 } ?? "User"
            let handle = ((dict["handle"] as? String)?.trimmed).flatMap { $0.isEmpty ? nil : $0 } ?? author
            result.append(SocialComment(
                id: id,
                author: author,
                handle: handle,
                text: text,
                relativeTime: ((dict["relativeTime"] as? String)?.trimmed).flatMap { $0.isEmpty ? nil : $0 } ?? "now",
                score: intValue(dict["score"]),
                depth: min(4, max(0, intValue(dict["depth"])))
            ))
        }
        return result
    }

    private static func intValue(_ raw: Any?) -> Int {
        if let n = raw as? Int { return n }
        if let d = raw as? Double { return Int(d) }
        if let s = raw as? String { return Int(s) ?? 0 }
        return 0
    }
}

// MARK: - Background iPhone WebView Bridge Serving Live Apple Watch Requests

@MainActor
final class WatchBridgeController: NSObject, ObservableObject, WKNavigationDelegate {
    fileprivate weak var webView: WKWebView?
    private var navigationContinuation: CheckedContinuation<Void, Never>?

    func handleRequest(_ request: WatchBridgeRequest, store: AppStore) async -> WatchBridgeResponse {
        guard let webView else {
            return WatchBridgeResponse(
                ok: !store.posts.isEmpty,
                signedIn: store.isWebSignedIn,
                handle: store.activeAccount?.handle,
                message: store.posts.isEmpty ? "Open \(AppBrand.appName) on iPhone to sync" : nil,
                posts: Array(store.posts.prefix(25))
            )
        }

        switch request.kind {
        case .fetchFeed:
            let targetURL = request.urlString.flatMap(URL.init(string:)) ?? URL(string: AppBrand.primaryWebURLString)!
            await loadURLAndWait(webView: webView, url: targetURL)
            if AppBrand.isMicroblog, let chQ = request.channelQuery, chQ == "x:following" || chQ == "x:foryou" {
                let jsArg = chQ == "x:following" ? "following" : "foryou"
                _ = try? await webView.evaluateJavaScript("window.__wristSwitchXTab('\(jsArg)')")
                try? await Task.sleep(nanoseconds: 1_100_000_000)
            }
            let (posts, signedIn, handle) = await pollForPosts(in: webView, maxAttempts: 12)
            if !posts.isEmpty {
                store.ingestCapturedWebFeed(posts: posts, pageURL: webView.url, pushToWatch: false)
            }
            return WatchBridgeResponse(
                ok: !posts.isEmpty,
                signedIn: signedIn || store.isWebSignedIn,
                handle: handle ?? store.activeAccount?.handle,
                message: posts.isEmpty ? (signedIn ? "No posts loaded yet — pull to refresh" : "Sign in to \(AppBrand.platformName) in the iPhone app") : nil,
                posts: Array(posts.prefix(25))
            )

        case .search:
            guard let query = request.query?.trimmed, !query.isEmpty,
                  let searchURL = AppBrand.searchWebURL(query: query) else {
                return WatchBridgeResponse(ok: false, signedIn: store.isWebSignedIn, message: "Enter a search query")
            }
            await loadURLAndWait(webView: webView, url: searchURL)
            let (posts, signedIn, handle) = await pollForPosts(in: webView, maxAttempts: 12)
            return WatchBridgeResponse(
                ok: !posts.isEmpty,
                signedIn: signedIn || store.isWebSignedIn,
                handle: handle ?? store.activeAccount?.handle,
                message: posts.isEmpty ? "No results found" : nil,
                posts: Array(posts.prefix(20))
            )

        case .fetchComments:
            guard let rawURL = request.urlString, let url = URL(string: rawURL) else {
                return WatchBridgeResponse(ok: false, signedIn: store.isWebSignedIn, message: "Invalid thread URL")
            }
            await loadURLAndWait(webView: webView, url: url)
            let comments = await pollForComments(in: webView, focalURL: rawURL, maxAttempts: 10)
            return WatchBridgeResponse(
                ok: true,
                signedIn: store.isWebSignedIn,
                handle: store.activeAccount?.handle,
                message: comments.isEmpty ? "No comments loaded yet" : nil,
                comments: Array(comments.prefix(25))
            )

        case .performAction:
            guard let interaction = request.interaction, let rawURL = request.urlString, let url = URL(string: rawURL) else {
                return WatchBridgeResponse(ok: false, signedIn: store.isWebSignedIn, message: "Missing action target")
            }
            if webView.url?.absoluteString != rawURL {
                await loadURLAndWait(webView: webView, url: url)
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            }
            let safeAction = jsStringLiteral(interaction.rawValue)
            let safeURL = jsStringLiteral(rawURL)
            let safeText = jsStringLiteral(request.text ?? "")
            let js = "window.__wristPerformAction(\(safeAction), \(safeURL), \(safeText))"
            if let res = try? await webView.evaluateJavaScript(js) as? [String: Any],
               let ok = res["ok"] as? Bool {
                return WatchBridgeResponse(ok: ok, signedIn: store.isWebSignedIn, message: res["message"] as? String)
            }
            return WatchBridgeResponse(ok: false, signedIn: store.isWebSignedIn, message: "Action did not complete")
        }
    }

    private func loadURLAndWait(webView: WKWebView, url: URL) async {
        navigationContinuation?.resume()
        navigationContinuation = nil
        webView.stopLoading()
        webView.load(URLRequest(url: url))
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            self.navigationContinuation = cont
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if let pending = self?.navigationContinuation {
                    self?.navigationContinuation = nil
                    pending.resume()
                }
            }
        }
    }

    private func pollForPosts(in webView: WKWebView, maxAttempts: Int) async -> ([SocialPost], Bool, String?) {
        var lastSignedIn = false
        var lastHandle: String?
        for attempt in 0..<maxAttempts {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 450_000_000) }
            if let dict = try? await webView.evaluateJavaScript("window.__wristExtractFeed()") as? [String: Any] {
                if let ident = dict["identity"] as? [String: Any] {
                    lastSignedIn = ident["signedIn"] as? Bool ?? lastSignedIn
                    if let h = (ident["handle"] as? String)?.trimmed, !h.isEmpty { lastHandle = h }
                }
                if let rawPosts = dict["posts"] as? [[String: Any]], !rawPosts.isEmpty {
                    let parsed = WatchBridgeParser.parsePosts(from: rawPosts)
                    if !parsed.isEmpty { return (parsed, lastSignedIn, lastHandle) }
                }
            }
        }
        return ([], lastSignedIn, lastHandle)
    }

    private func pollForComments(in webView: WKWebView, focalURL: String, maxAttempts: Int) async -> [SocialComment] {
        let js = "window.__wristExtractComments(\(jsStringLiteral(focalURL)))"
        for attempt in 0..<maxAttempts {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 450_000_000) }
            if let raw = try? await webView.evaluateJavaScript(js) as? [[String: Any]], !raw.isEmpty {
                let parsed = WatchBridgeParser.parseComments(from: raw)
                if !parsed.isEmpty { return parsed }
            }
        }
        return []
    }

    private func jsStringLiteral(_ value: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [value]),
           let json = String(data: data, encoding: .utf8),
           json.count >= 2 {
            return String(json.dropFirst().dropLast())
        }
        return "\"\""
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor [weak self] in
            if let pending = self?.navigationContinuation {
                self?.navigationContinuation = nil
                pending.resume()
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor [weak self] in
            if let pending = self?.navigationContinuation {
                self?.navigationContinuation = nil
                pending.resume()
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor [weak self] in
            if let pending = self?.navigationContinuation {
                self?.navigationContinuation = nil
                pending.resume()
            }
        }
    }
}

/// Invisible 1x1 WKWebView sharing the active account's WKWebsiteDataStore so Watch requests run without interrupting iPhone browsing.
struct WatchBridgeWebHost: UIViewRepresentable {
    @ObservedObject var bridge: WatchBridgeController
    let accountID: UUID
    let isEphemeral: Bool
    let sessionResetNonce: Int

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = isEphemeral ? .nonPersistent() : WKWebsiteDataStore(forIdentifier: accountID)
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let script = WKUserScript(source: WristDOMBridgeScript.source, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        config.userContentController.addUserScript(script)

        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        webView.navigationDelegate = bridge
        webView.alpha = 0.01
        webView.isUserInteractionEnabled = false
        bridge.webView = webView
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        bridge.webView = uiView
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) {
        uiView.stopLoading()
        uiView.navigationDelegate = nil
    }
}
