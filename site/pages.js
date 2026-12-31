// The words of https://hidden.console.so. They describe the version people can download.
// Read this file again when a new version is out.
const ORIGIN = 'https://hidden.console.so';
const SOURCE = 'https://github.com/consolelabs/hidden';
const DOWNLOAD = `${SOURCE}/releases/latest/download/Hidden-Bar-macos.zip`;
const STORE = 'https://apps.apple.com/app/hidden-bar/id1452453066';
const BADGE = '<img class="store" src="/img/appstore.svg" alt="Download on the Mac App Store">';
const MAIL = 'support@console.so'; // private-data: allow our public support address
// A phone cannot install a Mac app, so there the main button writes a mail with the link.
const EMAIL_LINK = `mailto:?subject=${encodeURIComponent('Hidden Bar for Mac')}&amp;body=${encodeURIComponent(`${ORIGIN}/download/`)}`;

const NAV = [['Download', '/download/'], ['Support', '/support/'], ['Contribute', '/contribute/']];
const SHOTS = {
  settings: { file: 'settings.webp', width: 1200, height: 785, alt: 'Hidden Bar settings, General tab' },
  arrows: { file: 'arrows.webp', width: 1200, height: 471, alt: 'Hidden Bar settings, Appearance tab, with four arrow styles' }
};

// The menu bar people can click: a checkbox and css, no script.
const DEMO = `<div class="demo"><input type="checkbox" aria-label="Hide or show the icons">
<div class="desk"><div class="mb"><div class="m"><b>Notes</b><span>File</span><span>Edit</span></div>
<div class="hid"><svg viewBox="0 0 18 18"><rect x="4" y="3.5" width="10" height="12" rx="2"/><path d="M7 3.5V2.5h4v1M7 8h4M7 11h4"/></svg><svg viewBox="0 0 18 18"><path d="M10 2 4.5 10H9l-1 6 5.5-8H9z"/></svg><svg viewBox="0 0 18 18"><path d="M9 2.5c2.6 3 4.2 5 4.2 7.3a4.2 4.2 0 0 1-8.4 0C4.800 7.500 6.400 5.500 9 2.500z"/></svg><span class="x"><svg viewBox="0 0 18 18"><path d="M7 13.500V4l6.500-1.500v9"/><circle cx="5.200" cy="13.500" r="1.800"/><circle cx="11.700" cy="11.500" r="1.800"/></svg></span><span class="x"><svg viewBox="0 0 18 18"><path d="M5.200 13.500a3 3 0 0 1-.2-6 4.200 4.200 0 0 1 8-.4 3.200 3.200 0 0 1-.4 6.400z"/></svg></span><i></i></div><div class="arw"><svg viewBox="0 0 18 18"><path d="m7 4.500 4.500 4.500L7 13.500"/></svg></div>
<div class="keep"><svg viewBox="0 0 18 18"><path d="M2.500 7a9.500 9.500 0 0 1 13 0M5 9.800a6 6 0 0 1 8 0M7.400 12.400a2.500 2.500 0 0 1 3.200 0"/></svg><svg viewBox="0 0 18 18"><circle cx="8" cy="8" r="4.500"/><path d="m11.500 11.500 3.500 3.500"/></svg><svg viewBox="0 0 18 18"><rect x="2.500" y="3.500" width="13" height="4.500" rx="2.250"/><rect x="2.500" y="10.500" width="13" height="4.500" rx="2.250"/><circle cx="5" cy="5.750" r=".6"/><circle cx="13" cy="12.750" r=".6"/></svg><span><span class="wide">Wed </span>9:41<span class="wide"> AM</span></span></div></div>
<div class="lab lh"><span class="wide">Hidden with one click</span><span class="slim">Hides</span></div><div class="lab lk"><span class="wide">Always shown</span><span class="slim">Stays</span></div></div>
<p class="cap small muted"><span class="a"><span class="wide">Try it: click the arrow.</span><span class="slim">Tap the arrow.</span></span><span class="b"><span class="wide">Tidy. Click the arrow again to bring them back.</span><span class="slim">Tidy. Tap again to bring them back.</span></span></p></div>`;

// worker.js puts "What people say" after the list <ul class="feat">, so keep exactly one.
const home = (c) => `<section class="hero">${c.icon}<h1>Hidden Bar</h1>
<p class="lede">Hide the menu bar icons you don’t need. One click brings them back.</p>
<div class="cta"><a class="button wide" href="${DOWNLOAD}">Download for Mac</a><!--email_off--><a class="button slim" href="${EMAIL_LINK}">Email me the link</a><!--/email_off--></div>
<p class="muted small slim">Hidden Bar runs on a Mac, so open the link there.<br>Free and open source. Needs macOS 13 or later.</p>
<p class="muted small wide">Free and open source. Needs macOS 13 or later.<br>Also on the <a href="${STORE}">Mac App Store</a>, for macOS 13 to 26.</p>
${DEMO}</section><p class="intro">Hidden Bar puts an arrow in your menu bar. Icons on one side of it hide, icons on the other side stay. Click the arrow to see everything, and click again to tidy up. There is no account and no tracking.</p>
<h2>Set it up in three steps</h2>
<ol class="steps"><li><a href="${DOWNLOAD}">Download Hidden Bar</a>, drag it to your Applications folder and open it.</li>
<li>Hold ⌘ and drag the icons you want to hide to the left of the line. On macOS 27 there is no line: drag them to the left of the arrow.</li>
<li>Click the arrow. That’s it.</li></ol>
<h2>What it does</h2>
<ul class="feat"><li><b>Hides again by itself.</b> After 5 seconds, a minute, or never. You choose.</li>
<li><b>Keeps some icons out of sight for good.</b> Turn on the always-hidden section, and Option-click the arrow when you need one of them.</li>
<li><b>Opens without the arrow.</b> Use a keyboard shortcut, rest the pointer on the menu bar, scroll on it, or shake the pointer at the top of the screen.</li>
<li><b>Hides more while you present.</b> On macOS 27, presentation mode hides every app icon, and the apps you mark as sensitive stay hidden even if you click the arrow.</li></ul>
<h2>Settings that stay simple</h2>
<p>A small picture of your menu bar shows which icons hide and which stay.</p>
${c.shot(SHOTS.settings)}
<p>Pick the arrow you like, or let it fade until you need it.</p>
${c.shot(SHOTS.arrows, 'whole')}
<h2>Free and open source</h2>
<p>Hidden Bar is free, under the MIT license, and has been downloaded from GitHub more than a million times. The app speaks 15 languages, and 26 people have written code for it. The source is on <a href="${SOURCE}">GitHub</a>.</p>
${c.family}`;

// No version number here, it would go stale.
const download = (c) => `<h1>Download Hidden Bar</h1>
<p class="lede">There are two versions. Both are free. On macOS 27, take the one from this page.</p>
<section class="card"><h2>Hidden Bar for Mac</h2><p class="muted">The latest version, for macOS 13 or later. Notarized by Apple. <a href="${SOURCE}/releases">What’s new</a></p>
<p class="act"><a class="button" href="${DOWNLOAD}">Download for Mac</a></p>
<p class="small">With Homebrew: <code>brew install --cask hiddenbar</code></p></section>
<section class="card"><h2>Mac App Store</h2><p class="muted">For macOS 13 to 26. It can’t hide icons on macOS 27.</p><p class="act"><a href="${STORE}">${BADGE}</a></p></section>
<h2>Which one should I get?</h2>
<table class="which"><thead><tr><td></td><th scope="col">From this page</th><th scope="col">Mac App Store</th></tr></thead><tbody>
<tr><th scope="row">Hides icons on macOS 27</th><td>Yes</td><td>No</td></tr>
<tr><th scope="row">Finds icons behind the notch, on macOS 26 and earlier</th><td>Yes</td><td>No</td></tr>
<tr><th scope="row">Presentation mode</th><td>Yes, on macOS 27</td><td>No</td></tr>
<tr><th scope="row">Updates</th><td>Hidden Bar checks for them</td><td>The App Store does it</td></tr></tbody></table>
<h2>Install</h2><ol class="steps"><li>Open the download and drag Hidden Bar to your Applications folder. On macOS 27 it only works from there.</li>
<li>Open it. The arrow appears in your menu bar.</li>
<li>On macOS 27, allow Accessibility when Hidden Bar asks. It needs this to see where your icons are.</li></ol>
<h2>Move from the App Store version</h2>
<ol class="steps"><li>Quit Hidden Bar and move it to the Trash.</li><li>Install the version from this page and open it.</li><li>Choose to import your settings when it offers. To do it later, open Settings › Advanced.</li></ol>
<h2>Only download it from here</h2>
<p>Console Labs publishes Hidden Bar on GitHub, Homebrew and the Mac App Store. Other sites that offer it, such as hiddenbar.app, are not ours.</p>
<h2>An older Mac</h2><p>For macOS 10.13 to 12, get <a href="${SOURCE}/releases/tag/v1.10">version 1.10</a>, the last one that runs there.</p>`;

const support = (c) => `<h1>Support</h1>
<p class="lede">Most problems have a quick fix below. If yours doesn’t, <a href="${SOURCE}/issues">report it on GitHub</a> or email ${c.mail(MAIL)}.</p>
<p>Say which macOS you use, your Hidden Bar version and what happened. The version is in Settings › About.</p>
<section class="card"><h2>Find your problem</h2><ul class="toc"><li><a href="#nothing-hides">Nothing hides on macOS 27</a></li><li><a href="#icon-hidden">An icon I want is hidden</a></li><li><a href="#notch">An icon is missing next to the notch</a></li><li><a href="#focus-now-playing">Focus or Now Playing stays hidden</a></li><li><a href="#second-arrow">A second arrow « appears</a></li><li><a href="#date">The date is gone from the clock</a></li><li><a href="#language">The app is in the wrong language</a></li><li><a href="#log">Send us a log</a></li></ul></section>
<h2 id="nothing-hides">Nothing hides on macOS 27</h2>
<ol class="steps"><li>Check which version you have. The App Store version can’t hide icons on macOS 27. <a href="/download/">Get the other one</a>; it can import your settings.</li><li>Make sure Hidden Bar is in your Applications folder.</li><li>Open System Settings › Privacy &amp; Security › Accessibility and turn on Hidden Bar.</li></ol>
<h2 id="icon-hidden">An icon I want is hidden</h2>
<p>Click the arrow to show everything. Then hold ⌘ and drag the icon to the right of the arrow. macOS puts new icons on the far left, so a new app can start out hidden. You only have to move it once.</p>
<h2 id="notch">An icon is missing next to the notch</h2>
<p>On macOS 26 and earlier, macOS doesn’t draw icons that don’t fit beside the notch. Right-click the arrow and choose Show Notch Items, then pick the icon from the list. The App Store version doesn’t have this.</p>
<h2 id="focus-now-playing">Focus or Now Playing stays hidden</h2>
<p>macOS 27 hides some of its own items whenever any app hides icons: Focus, Now Playing, camera controls and Live Activities. It does the same to apps that run from outside the Applications folder, such as the menu bar part of iStat Menus.</p>
<p>To keep them in view, open Settings › Advanced and turn on “Pause hiding while macOS shows Now Playing, Focus and similar items”. Your other icons then stay visible too, for as long as one of those items shows.</p>
<h2 id="second-arrow">A second arrow « appears</h2>
<p>That one belongs to macOS 27. It holds the icons that don’t fit in the menu bar, and macOS has no setting to turn it off. To open both at once, turn on “Also open « on a double click” in Settings › General.</p>
<h2 id="date">The date is gone from the clock</h2>
<p>This can happen on macOS 26 and earlier while icons are hidden. In System Settings › Control Center › Clock, set Show date to Always.</p>
<h2 id="language">The app is in the wrong language</h2><p>Choose one of 15 languages in Settings › General › App language, then restart Hidden Bar.</p>
<h2 id="log">Send us a log</h2><p>Quit Hidden Bar, then run this in Terminal and make the problem happen again:</p>
<p><code>open --stderr ~/Desktop/hiddenbar.log "/Applications/Hidden Bar.app"</code></p>
<p>The file lists the apps in your menu bar, so read it before you share it.</p>
<h2 id="credits">Music in the video</h2>
<p>Happy Beats / Business Moves Vol. 12 by Sascha Ende, <a href="https://ende.app">ende.app</a>, <a href="https://creativecommons.org/licenses/by/4.0/">CC BY 4.0</a>, shortened and made quieter.</p>`;

const contribute = () => `<h1>Contribute</h1>
<p class="lede">Hidden Bar is made by Console Labs and the people on this page. You can help with a report, a translation or code.</p>
<section class="card"><h2>Report a problem or an idea</h2><p>Look through the open issues first. If yours is there, a thumbs-up counts. If not, tell us your macOS, your Hidden Bar version and what happened.</p><p class="act"><a class="button" href="${SOURCE}/issues">Open an issue on GitHub</a></p></section>
<h2>Translate</h2><p>Hidden Bar speaks Arabic, Chinese (Simplified and Traditional), Croatian, English, French, German, Italian, Japanese, Korean, Polish, Brazilian Portuguese, Turkish, Ukrainian and Vietnamese. To add yours, or to fix a word that reads wrong, open a pull request with the text file for that language.</p>
<h2>Write code</h2>
<ol class="steps"><li>Open an issue before anything bigger than a small fix, so we agree on it first.</li><li>Run the tests: <code>scripts/test.sh --unit-only</code></li><li>If people will see the change, add screenshots, in light and dark if the look changes.</li><li>If you add new text, add it to every language in the same commit.</li></ol>
<p>The <a href="${SOURCE}/blob/develop/CONTRIBUTING.md">contributing guide</a> has the rest. Report a security problem in private, the way the <a href="${SOURCE}/blob/develop/SECURITY.md">security page</a> says.</p>
<h2>Contributors</h2><p>Thank you to the 26 people who have written code for Hidden Bar:</p><p>tieubao, phucledien, siliconprime-thanhduc, viettrungphan, p-z-l, DragonNameLeo, Corados, pan93412, C-uo, L1cardo, neegool, rakleed, Retromadee, s-valent, hongdongjian, jrthsr700tmax, suda-3156, kawarimidoll, KevinBongart, skeithtan, Jay-lol, israelshirk, xgustavu, vladimyr, AlexPlum405 and imabhaysutar.</p><p class="muted small">Names come from GitHub and are updated at each release.</p>`;

const privacy = (c) => `<h1>Privacy</h1>
<p class="lede">Hidden Bar doesn’t collect anything about you.</p>
<h2>What leaves your Mac</h2><p>The version from our download page can check for updates. To do that, it asks GitHub for a public file with the latest version number. It sends no personal information and nothing about your Mac’s setup. You can turn this off in Settings › About.</p><p>The App Store version doesn’t check by itself. The App Store updates it.</p>
<h2>What stays on your Mac</h2><p>Your settings. On macOS 27, Hidden Bar also uses the Accessibility permission to see where your menu bar icons are.</p>
<h2>Third parties</h2><p>Hidden Bar uses no third-party service that could collect information to identify you.</p>
<h2>The mail list</h2><p>This website has a field for our mail list, at the end of the first page. If you type your mail address there and confirm it, we keep the address, the site and the day until you leave the list. If you do not confirm it, we delete it after 48 hours. Cloudflare sends the mails for us and keeps some records longer. The app has nothing to do with it. <a href="https://letters.console.so/privacy">What we keep</a></p>
<h2>Questions</h2><p>Email ${c.mail(MAIL)}.</p>`;

const notFound = () => `<h1>Page not found</h1>
<p class="lede">This page doesn’t exist. <a href="/">Go to the home page</a>.</p>`;

const PAGES = [
  { path: '', title: 'Hidden Bar · Hide menu bar icons', description: 'Hide the menu bar icons you don’t need. One click brings them back.', body: home },
  { path: 'download/', nav: 'Download', title: 'Download Hidden Bar', description: 'There are two versions. Both are free. On macOS 27, take the one from this page.', body: download },
  { path: 'support/', nav: 'Support', title: 'Support · Hidden Bar', description: 'Most problems have a quick fix below.', body: support },
  { path: 'contribute/', nav: 'Contribute', title: 'Contribute · Hidden Bar', description: 'Hidden Bar is made by Console Labs and the people on this page. You can help with a report, a translation or code.', body: contribute },
  { path: 'privacy/', title: 'Privacy · Hidden Bar', description: 'Hidden Bar doesn’t collect anything about you.', body: privacy },
  { path: '404.html', noindex: true, title: 'Page not found · Hidden Bar', description: 'This page doesn’t exist.', body: notFound }
];

// The row at the end of the home page.
const APPS = [
  { id: 'blurred', name: 'Blurred', line: 'Dim every window but one', site: 'https://blurred.console.so' },
  { id: 'hacker-bar', name: 'Hacker Bar', line: 'Hacker News in the menu bar', site: 'https://hackerbar.console.so' },
  { id: 'spacedown', name: 'Spacedown', line: 'Read Markdown in Quick Look', site: 'https://spacedown.console.so' },
  { id: 'mini-host', name: 'Mini Host', line: 'See what your Mac at home runs', site: 'https://minihost.console.so' }
];

// The picture other sites show for a link: 2400 x 1260.
const SHARE = { file: 'og.jpg', alt: 'A Mac menu bar full of icons, and the same bar after one click on the arrow. Clear your menu bar.' };
const FOOTER = [['Home', '/'], ...NAV, ['Privacy', '/privacy/'], ['Source on GitHub', SOURCE]];

module.exports = { ORIGIN, NAV, FOOTER, PAGES, APPS, SHARE };
