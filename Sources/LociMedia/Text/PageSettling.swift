import Foundation

/// A script, run in the page, that resolves once the page's text has stopped changing. A page full of text is
/// done after 100 ms without a change, or 2 s after it first had that much. An app that fetches its text after it
/// loads, as X, Notion and Zhihu do, first shows only its own frame: nothing, or a few hundred characters of menus
/// and sign-in prompts, sitting still for half a second or more while the text is on its way. So an empty page waits
/// for text, a page with little text is done only after 1.5 s without a change, and nothing waits past 8 s.
enum PageSettling {
  static let script = #"""
    return await new Promise(resolve => {
      const full = 2000;
      const textLength = () => (document.body ? document.body.innerText.trim().length : 0);
      let settled = null;
      let fullCap = null;
      let done = false;
      const finish = () => {
        if (done) return;
        done = true;
        clearTimeout(settled);
        clearTimeout(fullCap);
        clearTimeout(cap);
        observer.disconnect();
        resolve(true);
      };
      const schedule = () => {
        clearTimeout(settled);
        const length = textLength();
        if (length > full) {
          if (!fullCap) fullCap = setTimeout(finish, 2000);
          settled = setTimeout(finish, 100);
        } else if (length > 0) {
          settled = setTimeout(finish, 1500);
        }
      };
      const cap = setTimeout(finish, 8000);
      const observer = new MutationObserver(() => schedule());
      observer.observe(document.documentElement, { childList: true, subtree: true, characterData: true });
      schedule();
    });
    """#
}
