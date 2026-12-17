// Everything here is an extra: without it the page still reads and links.
const $ = (id) => document.getElementById(id);

const still = matchMedia('(prefers-reduced-motion: reduce)');

// The tour of the app is a row of tabs.
const tours = [...document.querySelectorAll('.tour')];
function underline(list) {
	const tab = list.querySelector('[aria-selected=true]');
	list.style.setProperty('--x', `${tab.offsetLeft}px`);
	list.style.setProperty('--w', tab.offsetWidth);
}
// `slide`: a click moves the line and the screen toward the new tab. With the keyboard nothing moves.
function show(tab, slide = false) {
	const list = tab.parentElement;
	const tabs = [...list.children];
	const from = tabs.findIndex((t) => t.ariaSelected === 'true');
	const to = tabs.indexOf(tab);
	for (const t of tabs) {
		const on = t === tab;
		t.ariaSelected = on;
		t.tabIndex = on ? 0 : -1;
		$(t.hash.slice(1)).hidden = !on;
	}
	list.toggleAttribute('data-slide', slide && !still.matches);
	underline(list);
	list.scrollTo({ left: tab.offsetLeft - (list.clientWidth - tab.clientWidth) / 2, behavior: slide ? 'auto' : 'instant' });
	if (!slide || from === to) return;
	const start = still.matches ? { opacity: 0 } : { opacity: 0, translate: `${to > from ? 2 : -2}rem 0` };
	[...$(tab.hash.slice(1)).children].forEach((part, i) =>
		part.animate([start, {}], { duration: 320, delay: i * 50, easing: 'cubic-bezier(0.23, 1, 0.32, 1)', fill: 'backwards' })
	);
}
for (const tour of tours) {
	const list = tour.querySelector('.tabs');
	const tabs = [...list.children];
	show(tabs[0]);
	// Fonts arriving or a narrower window move the tabs; the line follows at once.
	const sized = new ResizeObserver(() => (list.removeAttribute('data-slide'), underline(list)));
	for (const tab of tabs) sized.observe(tab);
	sized.observe(list);
	// The picture starts to load as the pointer reaches its tab, so it's there when the screen slides in.
	list.addEventListener('pointerover', (e) => {
		const tab = e.target.closest('[role=tab]');
		if (tab) $(tab.hash.slice(1)).querySelector(isDark() ? '.on-dark' : '.on-light').loading = 'eager';
	});
	list.addEventListener('keydown', (e) => {
		const at = tabs.indexOf(e.target);
		const to = { ArrowRight: at + 1, ArrowLeft: at - 1, Home: 0, End: tabs.length - 1, ' ': at }[e.key];
		if (to === undefined) return;
		e.preventDefault();
		const tab = tabs.at(to % tabs.length);
		show(tab);
		tab.focus();
	});
}

// What is below the screen comes in as it's reached, once. Things reached together take turns.
if (!still.matches) {
	const split = (text, className, wrap) => {
		const pieces = text.data.split(className === 'word' ? /(\s+)/ : /(\d)/).map((piece) => {
			if (!(className === 'word' ? /\S/ : /^\d$/).test(piece)) return piece;
			const span = document.createElement('span');
			span.className = className;
			span.textContent = piece;
			wrap(span);
			return span;
		});
		text.replaceWith(...pieces);
	};
	const texts = (el) => {
		const walk = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
		const found = [];
		while (walk.nextNode()) found.push(walk.currentNode);
		return found;
	};
	const seen = new IntersectionObserver(
		(entries) => {
			const turns = new Map(); // each group counts its own
			for (const { target } of entries.filter((e) => e.isIntersecting)) {
				const turn = turns.get(target.parentElement) ?? 0;
				turns.set(target.parentElement, turn + 1);
				seen.unobserve(target);
				target.style.setProperty('--i', turn);
				target.classList.replace('wait', 'in');
			}
		},
		{ rootMargin: '0px 0px -12%' }
	);
	const parts = '.sec > *, .try, .after, .tour, .cards > li, .steps > li, .bill > *, .faq > details, .closing-words > *, .chat > li, .eclipse, .phase > *';
	for (const el of [...document.querySelectorAll(parts)].filter((el) => el.getBoundingClientRect().top > innerHeight)) {
		let n = 0;
		if (el.matches('h2')) for (const t of texts(el)) split(t, 'word', (span) => span.style.setProperty('--i', n++));
		for (const price of el.querySelectorAll('.price strong, .numbers strong')) {
			n = 0;
			for (const t of texts(price))
				split(t, 'digit', (span) => {
					span.style.setProperty('--d', span.textContent);
					span.style.setProperty('--n', n++);
				});
		}
		el.classList.add('wait');
		seen.observe(el);
	}
}

// Section links scroll there and leave the address clean. The scroll itself is smooth in CSS.
function goTo(section) {
	if (section.role === 'tabpanel') {
		show($(`${section.id}-tab`));
		section = section.closest('section');
	}
	$('menu').hidePopover?.();
	section.scrollIntoView();
	section.tabIndex = -1;
	section.focus({ preventScroll: true });
}
document.addEventListener('click', (e) => {
	const link = e.target.closest('a[href^="#"]:not(.skip)');
	if (!link || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
	const section = $(link.hash.slice(1));
	if (!section) return;
	e.preventDefault();
	if (link.role === 'tab') show(link, e.detail > 0); // Enter clicks too, with a detail of 0
	else goTo(section);
});
// Arriving from another page at a section.
const arrived = location.hash && $(location.hash.slice(1));
if (arrived) {
	history.replaceState(null, '', location.pathname);
	goTo(arrived);
}

// Over the hero the header has no box; once the page moves it becomes glass.
const float = () => document.body.toggleAttribute('data-scrolled', scrollY > 24);
addEventListener('scroll', float, { passive: true });
float();

const root = document.documentElement;
const isDark = () => (root.dataset.theme ? root.dataset.theme === 'dark' : matchMedia('(prefers-color-scheme: dark)').matches);
$('theme').addEventListener('click', () => {
	root.dataset.theme = isDark() ? 'light' : 'dark';
	try {
		localStorage.setItem('unkeep-theme', root.dataset.theme);
	} catch {
		// Storage blocked: the theme lasts until the page closes.
	}
});

// Try it: each app's files are in the page; this shows the chosen one and its command (Sources/UnkeepCLI/main.swift).
const form = $('builder');
if (form) {
	const label = $('copy').querySelector('span');
	const draw = () => {
		const app = form.querySelector('[name=app]:checked');
		for (const found of form.querySelectorAll('.found')) {
			found.hidden = found.dataset.for !== app.value;
			if (!found.hidden) $('plain').textContent = found.querySelector('.why').textContent;
		}
		const name = app.dataset.command;
		$('command').textContent = `unkeep uninstall ${name.includes(' ') ? `'${name}'` : name}`;
		label.textContent = 'Copy';
	};
	form.addEventListener('change', draw);
	form.addEventListener('submit', (e) => e.preventDefault());
	$('copy').addEventListener('click', async () => {
		try {
			await navigator.clipboard.writeText($('command').textContent);
			label.textContent = 'Copied';
		} catch {
			// Not allowed to copy: select it, so the person can.
			getSelection().selectAllChildren($('command'));
			label.textContent = 'Press ⌘C';
		}
	});
	draw(); // the browser may have kept what was chosen before a reload
}
