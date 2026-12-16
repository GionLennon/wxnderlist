// Safari runs this in the page before the share extension opens (NSExtensionJavaScriptPreprocessingFile):
// the page's address, what it says about itself (og: tags, else the title and description) and what's selected.
var Preprocess = function () {};
Preprocess.prototype = {
  run: function (args) {
    var meta = function (name) {
      var el = document.querySelector('meta[property="' + name + '"], meta[name="' + name + '"]');
      return el && el.content ? String(el.content).trim() : "";
    };
    var image = meta("og:image") || meta("twitter:image");
    try { if (image) { image = new URL(image, document.baseURI).href; } } catch (e) { image = ""; }
    args.completionFunction({
      url: document.URL,
      title: meta("og:title") || document.title || "",
      description: meta("og:description") || meta("description") || "",
      image: image,
      site: meta("og:site_name") || "",
      selection: String(window.getSelection ? window.getSelection() : "").trim()
    });
  }
};
var ExtensionPreprocessingJS = new Preprocess();
