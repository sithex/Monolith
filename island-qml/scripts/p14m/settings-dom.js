(() => {
  const panel = document.querySelector('.settings-panel');
  const r = e => { const {x,y,width,height} = e.getBoundingClientRect(); return [x,y,width,height] };
  return {
    panel:r(panel),
    content:r(panel.querySelector('.settings-content')),
    head:r(panel.querySelector('.settings-section-head')),
    font:getComputedStyle(panel).fontFamily,
    monitors:[...panel.querySelectorAll('.settings-checklist > span[data-connected="true"]')].map(e=>e.textContent.trim()),
    layoutStyles:[...panel.querySelectorAll('[data-setting-id="sideButtons"] > *, [data-setting-id="islandSize"] > *, .le-chip, .companion-picker > *, .companion-group-title, .companion-grid > button, .companion-chip, .settings-checklist, .notch-color-control > *')].map(e=>{
      const s=getComputedStyle(e);
      return [e.className,r(e),s.marginTop,s.marginBottom,s.fontSize,s.lineHeight];
    }),
    cards:[...panel.querySelector('.settings-content').children].filter(e=>e.tagName==='SECTION').map((e)=>[e.ariaLabel ?? e.querySelector('h3')?.textContent,r(e)]),
    rows:Object.fromEntries([...panel.querySelectorAll('.settings-content [data-setting-id]')].map(e=>[e.dataset.settingId,{
      rect:r(e), label:e.querySelector(':scope > .label') ? r(e.querySelector(':scope > .label')) : null,
      controls:[...e.children].filter(c=>!c.matches('.label')).map(c=>[c.className,r(c)])
    }]))
  };
})()
