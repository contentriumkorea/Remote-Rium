/* WKContentWorld isolates expando properties, including MouseEvent.scale.
   UIEvent.detail, a native signed integer, survives that boundary. Restore the
   scale on the page's wrapper before the stage sees the synthetic gesture. */
(() => {
  'use strict';
  for (const kind of ['gesturestart','gesturechange','gestureend']) {
    window.addEventListener(kind,event=>{
      if(event.isTrusted || !(event instanceof MouseEvent) || event.target?.id!=='stage')return;
      if(!Number.isInteger(event.detail) || event.detail<1 || event.detail>1000000000)return;
      Object.defineProperty(event,'scale',{value:event.detail/1000000});
    },true);
  }
})();
