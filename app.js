(() => {
  // Authentic Clicktern Retina captures paired with WorkBuddy 5.13.1 target focus rects
  const sceneOrder = ["home", "folder", "at", "slash", "preview", "help"];
  const scenes = {
    home: {
      img: "assets/v060-home.png",
      alt: "Clicktern 选课首页原生界面",
      status: "打开后从五门实操课任选一门开始",
      nextLabel: "看第 3 步 →",
      ring: null
    },
    folder: {
      img: "assets/v060-step3-folder.png",
      alt: "Clicktern 第一课第 3 / 10 步：选择本地文件夹",
      status: "读到工作区切换后自动进入下一步",
      nextLabel: "模拟完成 →",
      ring: { left: "7.6%", top: "70.3%", width: "12.0%", height: "6.2%" }
    },
    at: {
      img: "assets/v060-step4-at.png",
      alt: "Clicktern 第一课第 4 / 10 步：输入 @ 引用资料",
      status: "检测到 @ 候选菜单后自动前进",
      nextLabel: "模拟完成 →",
      ring: { left: "6.2%", top: "43.2%", width: "87.6%", height: "27.0%" }
    },
    slash: {
      img: "assets/v060-step5-slash.png",
      alt: "Clicktern 第一课第 5 / 10 步：输入 / 查看技能指令",
      status: "检测到 / 指令菜单后自动前进",
      nextLabel: "看预览态 →",
      ring: { left: "6.2%", top: "43.2%", width: "87.6%", height: "27.0%" }
    },
    preview: {
      img: "assets/v060-preview.png",
      alt: "Clicktern 预览模式：预览 · 第 3 / 10 步",
      status: "预览后续步骤不计完成，随时回到实操",
      nextLabel: "看求助态 →",
      ring: null
    },
    help: {
      img: "assets/v060-help.png",
      alt: "Clicktern 遇到问题面板",
      status: "找不到按钮时可重定位、跳过或暂停",
      nextLabel: "回到首页 →",
      ring: null
    }
  };

  let current = "folder";
  let timer = null;

  const liveImg = document.getElementById("ck-live-img");
  const liveStatus = document.getElementById("ck-live-status");
  const liveNext = document.getElementById("ck-live-next");
  const focusRing = document.getElementById("wb-focus-ring");
  const segBtns = document.querySelectorAll(".seg-btn");
  const autoplayBtn = document.getElementById("autoplay-btn");

  function setScene(key) {
    const s = scenes[key];
    if (!s || !liveImg) return;
    current = key;

    liveImg.src = s.img;
    liveImg.alt = s.alt;
    if (liveStatus) liveStatus.textContent = s.status;
    if (liveNext) liveNext.textContent = s.nextLabel;

    if (focusRing) {
      if (s.ring) {
        focusRing.style.left = s.ring.left;
        focusRing.style.top = s.ring.top;
        focusRing.style.width = s.ring.width;
        focusRing.style.height = s.ring.height;
        focusRing.classList.add("is-visible");
      } else {
        focusRing.classList.remove("is-visible");
      }
    }

    segBtns.forEach((btn) => {
      const active = btn.getAttribute("data-scene") === key;
      btn.classList.toggle("is-active", active);
      btn.setAttribute("aria-selected", String(active));
    });
  }

  function nextScene() {
    const idx = sceneOrder.indexOf(current);
    const nextKey = sceneOrder[(idx + 1) % sceneOrder.length];
    setScene(nextKey);
  }

  function stopAutoplay() {
    if (timer) {
      clearInterval(timer);
      timer = null;
    }
    if (autoplayBtn) {
      autoplayBtn.classList.remove("is-playing");
      autoplayBtn.setAttribute("aria-pressed", "false");
      autoplayBtn.textContent = "自动轮播";
    }
  }

  function toggleAutoplay() {
    if (timer) {
      stopAutoplay();
      return;
    }
    if (autoplayBtn) {
      autoplayBtn.classList.add("is-playing");
      autoplayBtn.setAttribute("aria-pressed", "true");
      autoplayBtn.textContent = "暂停轮播";
    }
    nextScene();
    timer = setInterval(nextScene, 2800);
  }

  segBtns.forEach((btn) => {
    btn.addEventListener("click", () => {
      stopAutoplay();
      setScene(btn.getAttribute("data-scene"));
    });
  });

  if (liveNext) {
    liveNext.addEventListener("click", () => {
      stopAutoplay();
      nextScene();
    });
  }

  if (autoplayBtn) {
    autoplayBtn.addEventListener("click", toggleAutoplay);
  }

  setScene("folder");

  // Course accordion
  document.querySelectorAll(".course-item").forEach((item) => {
    const trigger = item.querySelector(".course-trigger");
    const panel = item.querySelector(".course-panel");
    if (!trigger || !panel) return;
    trigger.addEventListener("click", () => {
      const expanded = trigger.getAttribute("aria-expanded") === "true";
      trigger.setAttribute("aria-expanded", String(!expanded));
      item.classList.toggle("is-open", !expanded);
      panel.hidden = expanded;
    });
  });

  // Quick Look Lightbox
  const lightbox = document.getElementById("lightbox");
  const lightboxImg = document.getElementById("lightbox-img");
  const lightboxCaption = document.getElementById("lightbox-caption");

  function closeLightbox() {
    if (!lightbox) return;
    lightbox.hidden = true;
    document.body.style.overflow = "";
  }

  document.querySelectorAll("[data-lightbox-src]").forEach((btn) => {
    btn.addEventListener("click", () => {
      if (!lightbox || !lightboxImg) return;
      lightboxImg.src = btn.getAttribute("data-lightbox-src");
      lightboxImg.alt = btn.getAttribute("data-lightbox-caption") || "";
      if (lightboxCaption) {
        lightboxCaption.textContent = btn.getAttribute("data-lightbox-caption") || "";
      }
      lightbox.hidden = false;
      document.body.style.overflow = "hidden";
    });
  });

  document.querySelectorAll("[data-lightbox-close]").forEach((el) => {
    el.addEventListener("click", closeLightbox);
  });

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && lightbox && !lightbox.hidden) {
      closeLightbox();
    }
  });

  // One-click copy for SHA-256 and terminal command
  document.querySelectorAll("[data-copy-target]").forEach((btn) => {
    btn.addEventListener("click", async () => {
      const id = btn.getAttribute("data-copy-target");
      const target = id ? document.getElementById(id) : null;
      if (!target) return;
      const text = target.textContent.trim();
      try {
        await navigator.clipboard.writeText(text);
        const original = btn.textContent;
        btn.textContent = "已复制";
        setTimeout(() => {
          btn.textContent = original;
        }, 1800);
      } catch {
        const range = document.createRange();
        range.selectNodeContents(target);
        const sel = window.getSelection();
        sel.removeAllRanges();
        sel.addRange(range);
      }
    });
  });
})();
