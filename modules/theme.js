/* Light or dark mode. The person chooses it in the header; it is remembered on this device. Printing is always light. */
(function(){'use strict';
const KEY='noventra-theme',root=document.documentElement;let now='light';
const read=()=>{try{return localStorage.getItem(KEY)==='dark'?'dark':'light'}catch{return now}};
function show(mode){now=mode;root.setAttribute('data-theme',mode);window.dispatchEvent(new CustomEvent('noventra-theme',{detail:mode}))}
window.NoventraTheme={get:()=>now,set(mode){try{localStorage.setItem(KEY,mode)}catch{}show(mode)}};
show(read());
/* The same button on the sign-in page. */
const ICON={dark:'<circle cx="12" cy="12" r="4"/><path d="M12 2v2.5M12 19.5V22M2 12h2.5M19.5 12H22M4.9 4.9l1.8 1.8M17.3 17.3l1.8 1.8M4.9 19.1l1.8-1.8M17.3 6.7l1.8-1.8"/>',light:'<path d="M20 14.5A8.5 8.5 0 0 1 9.5 4 8.5 8.5 0 1 0 20 14.5z"/>'};
const paint=()=>document.querySelectorAll('[data-theme-toggle]').forEach(b=>{if(b.dataset.mode===now)return;b.dataset.mode=now;const l=now==='dark'?'light mode':'dark mode';b.title=l[0].toUpperCase()+l.slice(1);b.setAttribute('aria-label','Switch to '+l);b.innerHTML='<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'+ICON[now]+'</svg>'});
document.addEventListener('click',e=>{if(e.target.closest?.('[data-theme-toggle]'))window.NoventraTheme.set(now==='dark'?'light':'dark')});
window.addEventListener('noventra-theme',paint);
new MutationObserver(paint).observe(root,{childList:true,subtree:true});
window.addEventListener('storage',e=>{if(e.key===KEY)show(read())});
window.addEventListener('beforeprint',()=>root.setAttribute('data-theme','light'));
window.addEventListener('afterprint',()=>root.setAttribute('data-theme',now));
})();
