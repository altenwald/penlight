
const search=document.querySelector('#search');
if(search) search.addEventListener('input',()=>{const q=search.value.toLowerCase();const rows=[...document.querySelectorAll('.module-row')];rows.forEach(r=>r.hidden=!r.dataset.name.toLowerCase().includes(q));document.querySelector('#no-results').hidden=rows.some(r=>!r.hidden);});
const misses=document.querySelector('#misses');if(misses) misses.addEventListener('change',e=>document.body.classList.toggle('misses',e.target.checked));
const menu=document.querySelector('#menu');menu.addEventListener('click',()=>{const open=menu.getAttribute('aria-expanded')!=='true';menu.setAttribute('aria-expanded',String(open));document.body.classList.toggle('menu-open',open);});
document.querySelectorAll('#sidebar a').forEach(a=>a.addEventListener('click',()=>{document.body.classList.remove('menu-open');menu.setAttribute('aria-expanded','false');}));
