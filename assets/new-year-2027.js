(() => {
  const dialog = document.getElementById('zdnp-new-year');
  if (!dialog?.showModal) return;

  // Both the campaign and its daily limit use Skopje's calendar day.
  const calendar = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Europe/Skopje' });
  const today = calendar.format(new Date());
  const key = 'zdnp-new-year-2027';
  const stores = ['localStorage', 'sessionStorage'];
  function eligible() {
    if (today < '2026-12-31' || today >= '2027-01-15') return false;
    if (location.hash && location.hash !== '#pocetna') return false;
    // Some browsers allow reads but reject writes when storage is full.
    let readable = false;
    for (const store of stores) {
      try {
        if (window[store].getItem(key) === today) return false;
        readable = true;
      } catch {}
    }
    return readable;
  }
  if (!eligible()) return;

  const captions = {
    mk: {
      label: 'Новогодишна честитка',
      alt: '2027. Среќна Нова година и радосни празници! Ви посакуваме здравје, мир и повеќе време со најблиските. Нов почеток · Скопје, zdnp.org',
      close: 'Затвори', language: 'Македонски'
    },
    sq: {
      label: 'Urimi i Vitit të Ri',
      alt: '2027. Gëzuar Vitin e Ri dhe festat! Ju urojmë shëndet, paqe dhe më shumë kohë me të dashurit tuaj. Fillim i Ri · Shkup, zdnp.org',
      close: 'Mbyll', language: 'Shqip'
    }
  };

  const image = dialog.querySelector('img');
  const close = dialog.querySelector('.ny-close');
  const toggle = dialog.querySelector('.ny-switch');
  let dismissed = false;
  function loadCard(lang) {
    const copy = captions[lang];
    const other = lang === 'sq' ? 'mk' : 'sq';
    image.onload = () => {
      if (dismissed) return;
      dialog.lang = lang;
      dialog.setAttribute('aria-label', copy.label);
      image.alt = copy.alt;
      close.setAttribute('aria-label', copy.close);
      toggle.lang = other;
      toggle.textContent = other.toUpperCase();
      toggle.setAttribute('aria-label', captions[other].language);
      if (dialog.open) return;

      // Never interrupt someone who has started navigating while the image loaded.
      if (!eligible() || calendar.format(new Date()) !== today ||
          document.activeElement !== document.body || window.scrollY > 32) return;
      dialog.showModal();
      for (const store of stores) {
        try { window[store].setItem(key, today); break; } catch {}
      }
    };
    image.onerror = () => { if (dialog.open) dialog.close(); };
    image.src = '/assets/new-year-2027-' + lang + '.webp';
  }

  close.addEventListener('click', () => dialog.close());
  dialog.addEventListener('click', event => {
    if (event.target === dialog) dialog.close();
  });
  dialog.addEventListener('close', () => { dismissed = true; });
  toggle.addEventListener('click', () => loadCard(toggle.lang));
  loadCard(document.documentElement.lang === 'sq' ? 'sq' : 'mk');
})();
