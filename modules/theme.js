/* Light or dark mode. The person chooses it in the header; it is remembered on this device. Printing is always light. */
(function(){'use strict';
const KEY='noventra-theme',root=document.documentElement;let now='light';
const read=()=>{try{return localStorage.getItem(KEY)==='dark'?'dark':'light'}catch{return now}};
function show(mode){now=mode;root.setAttribute('data-theme',mode);window.dispatchEvent(new CustomEvent('noventra-theme',{detail:mode}))}
window.NoventraTheme={get:()=>now,set(mode){try{localStorage.setItem(KEY,mode)}catch{}show(mode)}};
show(read());
window.addEventListener('storage',e=>{if(e.key===KEY)show(read())});
window.addEventListener('beforeprint',()=>root.setAttribute('data-theme','light'));
window.addEventListener('afterprint',()=>root.setAttribute('data-theme',now));
})();
