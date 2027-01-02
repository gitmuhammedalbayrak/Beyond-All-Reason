// BAR-TR-Steampunk GitHub Pages helper script (vanilla ES6, zero dependencies)
(function () {
  "use strict";

  const prefersReducedMotion =
    window.matchMedia &&
    window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  // Mobile navigation toggle
  const navToggle = document.querySelector(".nav-toggle");
  const navLinks = document.querySelector(".nav-links");
  if (navToggle && navLinks) {
    navToggle.addEventListener("click", () => {
      const isOpen = navLinks.classList.toggle("open");
      navToggle.setAttribute("aria-expanded", String(isOpen));
    });
    navLinks.querySelectorAll("a").forEach((link) => {
      link.addEventListener("click", () => {
        navLinks.classList.remove("open");
        navToggle.setAttribute("aria-expanded", "false");
      });
    });
  }

  // Accessible tab switching (Fedora Linux / Windows 11)
  const tabButtons = Array.from(document.querySelectorAll('[role="tab"]'));
  const tabPanels = Array.from(document.querySelectorAll('[role="tabpanel"]'));

  function activateTab(targetBtn, focusBtn) {
    tabButtons.forEach((btn) => {
      const selected = btn === targetBtn;
      btn.setAttribute("aria-selected", String(selected));
      btn.setAttribute("tabindex", selected ? "0" : "-1");
    });
    const panelId = targetBtn.getAttribute("aria-controls");
    tabPanels.forEach((panel) => {
      panel.hidden = panel.id !== panelId;
    });
    if (focusBtn) {
      targetBtn.focus();
    }
  }

  tabButtons.forEach((btn, idx) => {
    btn.addEventListener("click", () => activateTab(btn, false));
    btn.addEventListener("keydown", (event) => {
      let nextIdx = null;
      if (event.key === "ArrowRight") nextIdx = (idx + 1) % tabButtons.length;
      else if (event.key === "ArrowLeft")
        nextIdx = (idx - 1 + tabButtons.length) % tabButtons.length;
      else if (event.key === "Home") nextIdx = 0;
      else if (event.key === "End") nextIdx = tabButtons.length - 1;
      if (nextIdx !== null) {
        event.preventDefault();
        activateTab(tabButtons[nextIdx], true);
      }
    });
  });

  // Toast feedback
  const toastEl = document.getElementById("toast");
  let toastTimer = null;

  function showToast(message) {
    if (!toastEl) return;
    toastEl.textContent = message;
    toastEl.classList.add("visible");
    window.clearTimeout(toastTimer);
    toastTimer = window.setTimeout(() => {
      toastEl.classList.remove("visible");
    }, 2000);
  }

  // Copy-to-clipboard with fallback
  function copyText(text) {
    if (navigator.clipboard && window.isSecureContext) {
      return navigator.clipboard.writeText(text);
    }
    return new Promise((resolve, reject) => {
      const area = document.createElement("textarea");
      area.value = text;
      area.setAttribute("readonly", "");
      area.style.position = "fixed";
      area.style.opacity = "0";
      document.body.appendChild(area);
      area.select();
      try {
        const ok = document.execCommand("copy");
        document.body.removeChild(area);
        if (ok) resolve();
        else reject(new Error("execCommand failed"));
      } catch (err) {
        document.body.removeChild(area);
        reject(err);
      }
    });
  }

  document.querySelectorAll(".copy-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      const block = btn.closest(".code-block");
      const codeEl = block ? block.querySelector("code") : null;
      if (!codeEl) return;
      const original = btn.textContent;
      copyText(codeEl.textContent.trim())
        .then(() => {
          btn.textContent = "Kopyalandı!";
          btn.classList.add("copied");
          showToast("Komut panoya kopyalandı!");
          window.setTimeout(() => {
            btn.textContent = original;
            btn.classList.remove("copied");
          }, 1800);
        })
        .catch(() => {
          showToast("Kopyalama başarısız; metni elle seçin.");
        });
    });
  });

  // Subtle steampunk emblem gear rotation on scroll
  const heroEmblem = document.querySelector(".hero-emblem-lg");
  if (heroEmblem && !prefersReducedMotion) {
    let ticking = false;
    window.addEventListener(
      "scroll",
      () => {
        if (ticking) return;
        ticking = true;
        window.requestAnimationFrame(() => {
          const deg = (window.scrollY * 0.08) % 360;
          heroEmblem.style.transform = "rotate(" + deg.toFixed(2) + "deg)";
          ticking = false;
        });
      },
      { passive: true }
    );
  }
})();
