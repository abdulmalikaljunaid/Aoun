/* ════════════════════════════════════════════════════════════════
   Aoun (عون) — Landing Page Scripts (iOS Detection, Tabs, Download UX, FAQ)
   ════════════════════════════════════════════════════════════════ */

document.addEventListener('DOMContentLoaded', () => {
    const isIosDevice = (() => {
        const ua = navigator.userAgent || '';
        const isIosUa = /iPhone|iPad|iPod/i.test(ua);
        const isIpadOsDesktopUa =
            navigator.platform === 'MacIntel' && (navigator.maxTouchPoints || 0) > 1;
        return isIosUa || isIpadOsDesktopUa;
    })();

    // 1. Smart Device Detection: Highlight iOS CTA on iPhone/iPad
    if (isIosDevice) {
        document.body.classList.add('is-ios');
        document.querySelectorAll('[data-cta-group]').forEach(group => {
            const androidBtn = group.querySelector('[data-platform-cta="android"]');
            const iosBtn = group.querySelector('[data-platform-cta="ios"]');
            if (androidBtn && iosBtn) {
                androidBtn.classList.remove('btn-primary', 'btn-glow');
                androidBtn.classList.add('btn-secondary');

                iosBtn.classList.remove('btn-secondary');
                iosBtn.classList.add('btn-primary', 'btn-glow');
            }
        });
    }

    // 2. Installation Guide 2-Tab Switcher (Android APK | iOS PWA)
    const tabButtons = document.querySelectorAll('[data-install-tab]');
    const tabPanels = document.querySelectorAll('[data-install-panel]');

    const activateInstallTab = (platform) => {
        tabButtons.forEach(btn => {
            const isActive = btn.getAttribute('data-install-tab') === platform;
            btn.classList.toggle('active', isActive);
            btn.setAttribute('aria-selected', String(isActive));
        });
        tabPanels.forEach(panel => {
            const isActive = panel.getAttribute('data-install-panel') === platform;
            panel.classList.toggle('active', isActive);
            panel.hidden = !isActive;
        });
    };

    tabButtons.forEach(btn => {
        btn.addEventListener('click', () => {
            const target = btn.getAttribute('data-install-tab');
            if (target) activateInstallTab(target);
        });
    });

    activateInstallTab(isIosDevice ? 'ios' : 'android');

    // 3. Download Progress Toast & Button Feedback for APK Downloads
    let toastEl = null;
    let hideTimer = null;

    const showDownloadToast = (url) => {
        if (!toastEl) {
            toastEl = document.createElement('div');
            toastEl.className = 'download-toast';
            toastEl.setAttribute('role', 'status');
            toastEl.setAttribute('aria-live', 'polite');
            toastEl.innerHTML = `
                <div class="download-toast-header">
                    <div class="download-toast-title">
                        <span class="download-pulse"></span>
                        <span>جاري تنزيل تطبيق عون (v1.4.1)...</span>
                    </div>
                    <button type="button" class="download-toast-close" aria-label="إغلاق">×</button>
                </div>
                <div class="download-progress-track">
                    <div class="download-progress-bar"></div>
                </div>
                <p class="download-toast-tip">
                    تحقق من شريط الإشعارات لمتابعة التحميل. عند ظهور «Google Play للحماية»، اضغط <strong>مزيد من التفاصيل</strong> ثم <strong>التثبيت على أي حال</strong>.
                    <a href="${url}" class="download-retry-link" download>إعادة التحميل</a>
                </p>
            `;
            document.body.appendChild(toastEl);
            toastEl.querySelector('.download-toast-close').addEventListener('click', () => {
                toastEl.classList.remove('visible');
            });
        }

        requestAnimationFrame(() => toastEl.classList.add('visible'));
        clearTimeout(hideTimer);
        hideTimer = setTimeout(() => {
            if (toastEl) toastEl.classList.remove('visible');
        }, 16000);
    };

    document.querySelectorAll('[data-apk-download]').forEach(btn => {
        btn.addEventListener('click', () => {
            const url = btn.getAttribute('href');
            showDownloadToast(url);
            btn.classList.add('is-downloading');
            setTimeout(() => btn.classList.remove('is-downloading'), 3000);
        });
    });

    // 4. FAQ Accordion Toggle Logic
    const faqHeaders = document.querySelectorAll('.faq-header');

    faqHeaders.forEach(header => {
        header.addEventListener('click', () => {
            const card = header.closest('.faq-card');
            const isExpanded = header.getAttribute('aria-expanded') === 'true';

            document.querySelectorAll('.faq-card').forEach(otherCard => {
                if (otherCard !== card) {
                    otherCard.classList.remove('open');
                    const otherHeader = otherCard.querySelector('.faq-header');
                    if (otherHeader) otherHeader.setAttribute('aria-expanded', 'false');
                }
            });

            if (isExpanded) {
                header.setAttribute('aria-expanded', 'false');
                card.classList.remove('open');
            } else {
                header.setAttribute('aria-expanded', 'true');
                card.classList.add('open');
            }
        });
    });

    // 5. Smooth Navbar Scroll & Glass Elevation
    const navbar = document.getElementById('navbar');
    window.addEventListener('scroll', () => {
        if (window.scrollY > 40) {
            navbar.style.boxShadow = '0 10px 30px rgba(0, 0, 0, 0.4)';
        } else {
            navbar.style.boxShadow = 'none';
        }
    });

    console.log('عون | Aoun Landing Page initialized smoothly.');
});
