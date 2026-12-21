(function () {
  'use strict';

  var root = document.documentElement;

  // Appearance -------------------------------------------------------------
  var themeToggle = document.querySelector('.theme-toggle');
  var themeMeta = document.querySelector('meta[name="theme-color"]');

  function applyTheme(theme, persist) {
    root.dataset.theme = theme;
    if (persist) {
      try {
        localStorage.setItem('pt-theme', theme);
      } catch (e) {
        /* private mode */
      }
    }
    if (themeMeta) {
      themeMeta.setAttribute('content', theme === 'dark' ? '#1c1c1e' : '#f5f5f7');
    }
    if (themeToggle) {
      themeToggle.setAttribute(
        'aria-label',
        theme === 'dark' ? 'Switch to light appearance' : 'Switch to dark appearance'
      );
      themeToggle.setAttribute('aria-pressed', theme === 'dark' ? 'true' : 'false');
    }
  }

  applyTheme(root.dataset.theme === 'dark' ? 'dark' : 'light', false);

  if (themeToggle) {
    themeToggle.addEventListener('click', function () {
      applyTheme(root.dataset.theme === 'dark' ? 'light' : 'dark', true);
    });
  }

  // Follow the system appearance until the user picks one.
  if (window.matchMedia) {
    var media = window.matchMedia('(prefers-color-scheme: dark)');
    var onChange = function (event) {
      var saved = null;
      try {
        saved = localStorage.getItem('pt-theme');
      } catch (e) {
        /* ignore */
      }
      if (!saved) applyTheme(event.matches ? 'dark' : 'light', false);
    };
    if (media.addEventListener) media.addEventListener('change', onChange);
    else if (media.addListener) media.addListener(onChange);
  }

  // Mobile navigation ------------------------------------------------------
  var navToggle = document.querySelector('.nav-toggle');
  var siteNav = document.getElementById('site-nav');

  function closeNav() {
    if (!siteNav || !navToggle) return;
    siteNav.classList.remove('open');
    navToggle.setAttribute('aria-expanded', 'false');
    navToggle.setAttribute('aria-label', 'Open menu');
  }

  if (navToggle && siteNav) {
    navToggle.addEventListener('click', function () {
      var open = siteNav.classList.toggle('open');
      navToggle.setAttribute('aria-expanded', open ? 'true' : 'false');
      navToggle.setAttribute('aria-label', open ? 'Close menu' : 'Open menu');
    });

    siteNav.addEventListener('click', function (event) {
      if (event.target.closest('a')) closeNav();
    });

    document.addEventListener('keydown', function (event) {
      if (event.key === 'Escape') closeNav();
    });
  }

  // Latest GitHub release --------------------------------------------------
  var GITHUB_REPO = 'frankt2012/PrintTender';
  var platformPatterns = {
    macos: /\.dmg$/i,
    windows: /-setup\.exe$/i,
    android: /\.apk$/i,
  };

  function setReleaseVersion(tag) {
    if (!tag) return;
    var nodes = document.querySelectorAll('[data-release-version]');
    for (var i = 0; i < nodes.length; i++) {
      nodes[i].textContent = tag;
    }
  }

  function applyRelease(release) {
    if (!release || !release.tag_name) return;
    setReleaseVersion(release.tag_name);
    var assets = Array.isArray(release.assets) ? release.assets : [];
    Object.keys(platformPatterns).forEach(function (platform) {
      var asset = assets.find(function (item) {
        return platformPatterns[platform].test(item.name || '');
      });
      if (!asset || !asset.browser_download_url) return;
      var links = document.querySelectorAll('[data-platform-link="' + platform + '"]');
      for (var i = 0; i < links.length; i++) {
        links[i].href = asset.browser_download_url;
      }
    });
  }

  if (window.fetch) {
    fetch('https://api.github.com/repos/' + GITHUB_REPO + '/releases/latest', {
      headers: { Accept: 'application/vnd.github+json' },
    })
      .then(function (response) {
        if (!response.ok) throw new Error('HTTP ' + response.status);
        return response.json();
      })
      .then(applyRelease)
      .catch(function () {
        /* Static fallback links and version stay in place. */
      });
  }

  // Copy Homebrew command --------------------------------------------------
  function copyText(text) {
    if (navigator.clipboard && window.isSecureContext) {
      return navigator.clipboard.writeText(text);
    }
    return new Promise(function (resolve, reject) {
      var area = document.createElement('textarea');
      area.value = text;
      area.setAttribute('readonly', '');
      area.style.position = 'fixed';
      area.style.opacity = '0';
      document.body.appendChild(area);
      area.select();
      try {
        if (document.execCommand('copy')) resolve();
        else reject(new Error('copy failed'));
      } catch (error) {
        reject(error);
      }
      document.body.removeChild(area);
    });
  }

  var copyButtons = document.querySelectorAll('.copy-btn');
  for (var c = 0; c < copyButtons.length; c++) {
    copyButtons[c].addEventListener('click', function () {
      var button = this;
      var targetId = button.getAttribute('data-copy-target');
      var target = targetId ? document.getElementById(targetId) : null;
      if (!target) return;
      var label = button.querySelector('span') || button;
      var original = label.textContent;
      copyText(target.innerText.trim()).then(
        function () {
          label.textContent = 'Copied';
          button.classList.add('copied');
          window.setTimeout(function () {
            label.textContent = original;
            button.classList.remove('copied');
          }, 1600);
        },
        function () {
          label.textContent = 'Press copy manually';
          window.setTimeout(function () {
            label.textContent = original;
          }, 1600);
        }
      );
    });
  }

  // Screenshot lightbox ----------------------------------------------------
  var shots = Array.prototype.slice.call(document.querySelectorAll('[data-full]'));
  var lightbox = document.getElementById('lightbox');
  var lightboxImg = document.getElementById('lightbox-img');
  var lightboxCaption = document.getElementById('lightbox-caption');
  var currentIndex = 0;

  if (shots.length && lightbox && lightboxImg && lightboxCaption && lightbox.showModal) {
    var closeBtn = lightbox.querySelector('.lightbox-close');
    var prevBtn = lightbox.querySelector('.lightbox-nav.prev');
    var nextBtn = lightbox.querySelector('.lightbox-nav.next');

    function showShot(index) {
      currentIndex = (index + shots.length) % shots.length;
      var shot = shots[currentIndex];
      var thumb = shot.querySelector('img');
      lightboxImg.src = shot.getAttribute('data-full');
      lightboxImg.alt = thumb ? thumb.alt : '';
      lightboxCaption.textContent = shot.getAttribute('data-caption') || '';
    }

    function openShot(index) {
      showShot(index);
      lightbox.showModal();
      document.body.style.overflow = 'hidden';
    }

    function closeLightbox() {
      if (lightbox.open) lightbox.close();
    }

    shots.forEach(function (shot, index) {
      shot.addEventListener('click', function () {
        openShot(index);
      });
    });

    lightbox.addEventListener('close', function () {
      document.body.style.overflow = '';
    });

    lightbox.addEventListener('click', function (event) {
      if (event.target === lightbox) closeLightbox();
    });

    if (closeBtn) closeBtn.addEventListener('click', closeLightbox);
    if (prevBtn) {
      prevBtn.addEventListener('click', function () {
        showShot(currentIndex - 1);
      });
    }
    if (nextBtn) {
      nextBtn.addEventListener('click', function () {
        showShot(currentIndex + 1);
      });
    }

    document.addEventListener('keydown', function (event) {
      if (!lightbox.open) return;
      if (event.key === 'ArrowLeft') {
        event.preventDefault();
        showShot(currentIndex - 1);
      } else if (event.key === 'ArrowRight') {
        event.preventDefault();
        showShot(currentIndex + 1);
      }
    });
  }
})();
