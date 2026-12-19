const commentMetadataIcon =
  '<svg aria-hidden="true" width="16" height="16" aria-hidden="true" viewBox="0 0 16 16" stroke="currentColor" fill="none" stroke-width="1.25" stroke-linecap="round" stroke-linejoin="round"><path transform="translate(0 0)" d="M2.58 10.87c-0.5-0.88-0.78-1.89-0.78-2.98 0-3.45 2.77-6.19 6.24-6.19 3.44 0 6.21 2.75 6.21 6.2 0 3.46-2.77 6.2-6.21 6.2-0.71 0-1.4-0.12-2.05-0.34-0.37-0.13-0.64-0.16-1-0.07l-1.82 0.44c-0.62 0.15-1.04-0.27-0.89-0.9l0.4-1.28c0.1-0.41 0.11-0.71-0.1-1.08z"/></svg>'
const palettes = [
    {
      "bg.sunken": "#E4E4E4",
      "bg.base": "#F2F2F2",
      "bg.raised": "#FFFFFF",
      "bg.selected": "#F8F8F8",
      "border.subtle": "#E8E8E8",
      "border.base": "#E4E4E4",
      "border.selected": "#D8453B",
      "fill.base": "#E4E4E4",
      "fill.hover": "#DBDBDB",
      "fill.pressed": "#D4D4D4",
      "solid.base": "#E62E1E",
      "solid.hover": "#D13F36",
      "on.solid": "#FFFFFF",
      "fg.primary": "#2A2722",
      "fg.secondary": "#6F6F6F",
      "fg.tertiary": "#8F8F8F",
      buttons: "#6F6F6F",
      navActive: "#E62E1E",
      navIcon: "#E62E1E",
      pills: "#6F6F6F",
      filters: "#E62E1E",
      detailActions: "#6F6F6F",
      ribbon: "#E62E1E",
      title: "#2A2722",
      due: "#6F6F6F",
    },
    {
      "bg.sunken": "#171615",
      "bg.base": "#1D1D1C",
      "bg.raised": "#292827",
      "bg.selected": "#2F2E2D",
      "border.subtle": "#252423",
      "border.base": "#3E3D3C",
      "border.selected": "#E5574B",
      "fill.base": "#40403E",
      "fill.hover": "#494847",
      "fill.pressed": "#434241",
      "solid.base": "#EA3E35",
      "solid.hover": "#E96053",
      "on.solid": "#FFFFFF",
      "fg.primary": "#EEEAE3",
      "fg.secondary": "#696868",
      "fg.tertiary": "#585756",
      buttons: "#696868",
      navActive: "#EA3E35",
      navIcon: "#EA3E35",
      pills: "#696868",
      filters: "#EA3E35",
      detailActions: "#696868",
      ribbon: "#EA3E35",
      title: "#EEEAE3",
      due: "#696868",
    },
    {
      "bg.sunken": "#E5E5E7",
      "bg.base": "#F2F1F3",
      "bg.raised": "#FEFDFE",
      "bg.selected": "#F7F6F8",
      "border.subtle": "#EAE9EB",
      "border.base": "#E1E0E2",
      "border.selected": "#FFAE00",
      "fill.base": "#DBDADC",
      "fill.hover": "#D1D0D2",
      "fill.pressed": "#C4C3C5",
      "solid.base": "#FFAE00",
      "solid.hover": "#F7BC57",
      "on.solid": "#FFFFFF",
      "fg.primary": "#1C1B1D",
      "fg.secondary": "#6D6D71",
      "fg.tertiary": "#A0A0A3",
      buttons: "#6D6D71",
      navActive: "#FFAE00",
      navIcon: "#FFAE00",
      pills: "#6D6D71",
      filters: "#6D6D71",
      detailActions: "#6D6D71",
      ribbon: "#FFAE00",
      title: "#1C1B1D",
      due: "#6D6D71",
      "on.ribbon": "#FFFFFF",
    },
    {
      "bg.sunken": "#161616",
      "bg.base": "#1F1F1F",
      "bg.raised": "#282828",
      "bg.selected": "#2E2E2E",
      "border.subtle": "#242424",
      "border.base": "#383838",
      "border.selected": "#F6AE1A",
      "fill.base": "#383839",
      "fill.hover": "#404041",
      "fill.pressed": "#383839",
      "solid.base": "#F6AE1A",
      "solid.hover": "#FFBE4C",
      "on.solid": "#161616",
      "fg.primary": "#EBEBEA",
      "fg.secondary": "#9E9C9C",
      "fg.tertiary": "#6E6E6F",
      buttons: "#9E9C9C",
      navActive: "#F6AE1A",
      navIcon: "#F6AE1A",
      pills: "#9E9C9C",
      filters: "#9E9C9C",
      detailActions: "#9E9C9C",
      ribbon: "#F6AE1A",
      title: "#F6AE1A",
      due: "#9E9C9C",
    },
    {
      "bg.sunken": "#DCE0E8",
      "bg.base": "#E6E9EF",
      "bg.raised": "#EFF1F5",
      "bg.selected": "#DCE0E8",
      "border.subtle": "#DCE0E8",
      "border.base": "#CCD0DA",
      "border.selected": "#E64553",
      "fill.base": "#CCD0DA",
      "fill.hover": "#BCC0CC",
      "fill.pressed": "#ACB0BE",
      "solid.base": "#E64553",
      "solid.hover": "#D20F39",
      "on.solid": "#EFF1F5",
      "fg.primary": "#4C4F69",
      "fg.secondary": "#5C5F77",
      "fg.tertiary": "#6C6F85",
      buttons: "#5C5F77",
      navActive: "#7287FD",
      navIcon: "#7287FD",
      pills: "#5C5F77",
      filters: "#E64553",
      detailActions: "#5C5F77",
      ribbon: "#E64553",
      title: "#E64553",
      due: "#5C5F77",
    },
    {
      "bg.sunken": "#11111B",
      "bg.base": "#181825",
      "bg.raised": "#1E1E2E",
      "bg.selected": "#313244",
      "border.subtle": "#1E1E2E",
      "border.base": "#313244",
      "border.selected": "#7F849C",
      "fill.base": "#45475A",
      "fill.hover": "#585B70",
      "fill.pressed": "#585B70",
      "solid.base": "#F38BA8",
      "solid.hover": "#EBA0AC",
      "on.solid": "#11111B",
      "fg.primary": "#CDD6F4",
      "fg.secondary": "#9399B2",
      "fg.tertiary": "#6C7086",
      buttons: "#9399B2",
      navActive: "#74C7EC",
      navIcon: "#74C7EC",
      pills: "#9399B2",
      filters: "#F38BA8",
      detailActions: "#9399B2",
      ribbon: "#F38BA8",
      title: "#F38BA8",
      due: "#9399B2",
    },
    {
      "bg.sunken": "#F2E9E1",
      "bg.base": "#FAF4ED",
      "bg.raised": "#FEFBF8",
      "bg.selected": "#F4EDE8",
      "border.subtle": "#F4EDE8",
      "border.base": "#DFDAD9",
      "border.selected": "#CECACD",
      "fill.base": "#F4EDE8",
      "fill.hover": "#DFDAD9",
      "fill.pressed": "#CECACD",
      "solid.base": "#D7827E",
      "solid.hover": "#B4637A",
      "on.solid": "#FFFAF3",
      "fg.primary": "#575279",
      "fg.secondary": "#797593",
      "fg.tertiary": "#9893A5",
      buttons: "#797593",
      navActive: "#EA9D34",
      navIcon: "#EA9D34",
      pills: "#797593",
      filters: "#797593",
      detailActions: "#797593",
      ribbon: "#D7827E",
      title: "#575279",
      due: "#797593",
    },
    {
      "bg.sunken": "#191724",
      "bg.base": "#1F1D2E",
      "bg.raised": "#26233A",
      "bg.selected": "#403D52",
      "border.subtle": "#26233A",
      "border.base": "#524F67",
      "border.selected": "#524F67",
      "fill.base": "#524F67",
      "fill.hover": "#524F67",
      "fill.pressed": "#6E6A86",
      "solid.base": "#EB6F92",
      "solid.hover": "#EB6F92",
      "on.solid": "#191724",
      "fg.primary": "#E0DEF4",
      "fg.secondary": "#908CAA",
      "fg.tertiary": "#6E6A86",
      buttons: "#908CAA",
      navActive: "#F6C177",
      navIcon: "#F6C177",
      pills: "#908CAA",
      filters: "#908CAA",
      detailActions: "#908CAA",
      ribbon: "#EB6F92",
      title: "#F6C177",
      due: "#908CAA",
    },
    {
      "bg.sunken": "#E6E8EB",
      "bg.base": "#EEF0F2",
      "bg.raised": "#FFFFFF",
      "bg.selected": "#F8F9FA",
      "border.subtle": "#E5E7EB",
      "border.base": "#C5C5C8",
      "border.selected": "#C5C5C8",
      "fill.base": "#D1D6DC",
      "fill.hover": "#9AA4B2",
      "fill.pressed": "#CAD0D7",
      "solid.base": "#F29718",
      "solid.hover": "#DB9036",
      "on.solid": "#FFFFFF",
      "fg.primary": "#5C6166",
      "fg.secondary": "#828E9F",
      "fg.tertiary": "#828E9F",
      buttons: "#828E9F",
      navActive: "#22A4E6",
      navIcon: "#22A4E6",
      pills: "#828E9F",
      filters: "#22A4E6",
      detailActions: "#828E9F",
      ribbon: "#F29718",
      title: "#F29718",
      due: "#828E9F",
    },
    {
      "bg.sunken": "#010102",
      "bg.base": "#0D1017",
      "bg.raised": "#141821",
      "bg.selected": "#1B1F29",
      "border.subtle": "#1B1F29",
      "border.base": "#333B44",
      "border.selected": "#404953",
      "fill.base": "#333B44",
      "fill.hover": "#404953",
      "fill.pressed": "#4D5763",
      "solid.base": "#E6B450",
      "solid.hover": "#E0B664",
      "on.solid": "#0F131A",
      "fg.primary": "#BFBDB6",
      "fg.secondary": "#667381",
      "fg.tertiary": "#5A6673",
      buttons: "#59C2FF",
      navActive: "#59C2FF",
      navIcon: "#59C2FF",
      pills: "#59C2FF",
      filters: "#59C2FF",
      detailActions: "#59C2FF",
      ribbon: "#E6B450",
      title: "#E6B450",
      due: "#FF8F40",
    },
    {
      "bg.sunken": "#E3DECF",
      "bg.base": "#F0EBDC",
      "bg.raised": "#FEFAEF",
      "bg.selected": "#FBF5E6",
      "border.subtle": "#E6E1D3",
      "border.base": "#D5D0C2",
      "border.selected": "#E66868",
      "fill.base": "#E0DACC",
      "fill.hover": "#D6D0C2",
      "fill.pressed": "#CCC6B9",
      "solid.base": "#DFA000",
      "solid.hover": "#EBAE31",
      "on.solid": "#FDF6E3",
      "fg.primary": "#322E22",
      "fg.secondary": "#736E62",
      "fg.tertiary": "#858073",
      buttons: "#736E62",
      navActive: "#DFA000",
      navIcon: "#DFA000",
      pills: "#736E62",
      filters: "#736E62",
      detailActions: "#736E62",
      ribbon: "#DFA000",
      title: "#736E62",
      due: "#736E62",
    },
    {
      "bg.sunken": "#232A2E",
      "bg.base": "#2D353B",
      "bg.raised": "#343F44",
      "bg.selected": "#3D484D",
      "border.subtle": "#343F44",
      "border.base": "#4F585E",
      "border.selected": "#56635F",
      "fill.base": "#475258",
      "fill.hover": "#4F585E",
      "fill.pressed": "#475258",
      "solid.base": "#DBBC7F",
      "solid.hover": "#FCDC9E",
      "on.solid": "#2D353B",
      "fg.primary": "#D3C6AA",
      "fg.secondary": "#9DA9A0",
      "fg.tertiary": "#7A8478",
      buttons: "#9DA9A0",
      navActive: "#9DA9A0",
      navIcon: "#9DA9A0",
      pills: "#9DA9A0",
      filters: "#DBBC7F",
      detailActions: "#9DA9A0",
      ribbon: "#DBBC7F",
      title: "#DBBC7F",
      due: "#9DA9A0",
    },
    {
      "bg.sunken": "#D5EAE2",
      "bg.base": "#E9F1ED",
      "bg.raised": "#FFFFFF",
      "bg.selected": "#F4FAF7",
      "border.subtle": "#D3ECE0",
      "border.base": "#D4EAE0",
      "border.selected": "#12785E",
      "fill.base": "#C9EBDB",
      "fill.hover": "#BEE1D1",
      "fill.pressed": "#B4D7C7",
      "solid.base": "#12785E",
      "solid.hover": "#32876E",
      "on.solid": "#FFFFFF",
      "fg.primary": "#1B342A",
      "fg.secondary": "#12785E",
      "fg.tertiary": "#659983",
      buttons: "#12785E",
      navActive: "#12785E",
      navIcon: "#12785E",
      pills: "#12785E",
      filters: "#12785E",
      detailActions: "#12785E",
      ribbon: "#12785E",
      title: "#12785E",
      due: "#12785E",
    },
    {
      "bg.sunken": "#0C1613",
      "bg.base": "#161D1B",
      "bg.raised": "#1A2724",
      "bg.selected": "#1E302B",
      "border.subtle": "#152521",
      "border.base": "#1A2A26",
      "border.selected": "#56C699",
      "fill.base": "#273D37",
      "fill.hover": "#3A4C47",
      "fill.pressed": "#273D37",
      "solid.base": "#56C699",
      "solid.hover": "#2BA378",
      "on.solid": "#091411",
      "fg.primary": "#D7F4FF",
      "fg.secondary": "#6DC29D",
      "fg.tertiary": "#478B6E",
      buttons: "#6DC29D",
      navActive: "#6DC29D",
      navIcon: "#6DC29D",
      pills: "#6DC29D",
      filters: "#6DC29D",
      detailActions: "#6DC29D",
      ribbon: "#56C699",
      title: "#56C699",
      due: "#6DC29D",
    },
    {
      "bg.sunken": "#EDDAEB",
      "bg.base": "#F7EAF5",
      "bg.raised": "#FDFCFF",
      "bg.selected": "#FEF1FC",
      "border.subtle": "#F1DEEE",
      "border.base": "#E7D4E4",
      "border.selected": "#954190",
      "fill.base": "#E9CDE5",
      "fill.hover": "#DCC0D8",
      "fill.pressed": "#E9CDE5",
      "solid.base": "#954190",
      "solid.hover": "#8C3D87",
      "on.solid": "#FFFFFF",
      "fg.primary": "#4B3048",
      "fg.secondary": "#954190",
      "fg.tertiary": "#B15BAB",
      buttons: "#954190",
      navActive: "#954190",
      navIcon: "#954190",
      pills: "#954190",
      filters: "#954190",
      detailActions: "#954190",
      ribbon: "#954190",
      title: "#4B3048",
      due: "#954190",
    },
    {
      "bg.sunken": "#181322",
      "bg.base": "#1F1A29",
      "bg.raised": "#272232",
      "bg.selected": "#2C2639",
      "border.subtle": "#25202F",
      "border.base": "#353040",
      "border.selected": "#373346",
      "fill.base": "#3D364D",
      "fill.hover": "#453E55",
      "fill.pressed": "#3D364D",
      "solid.base": "#DD9AD6",
      "solid.hover": "#BC7BB6",
      "on.solid": "#16131D",
      "fg.primary": "#F2D3EE",
      "fg.secondary": "#DD9AD6",
      "fg.tertiary": "#9A6B95",
      buttons: "#DD9AD6",
      navActive: "#DD9AD6",
      navIcon: "#DD9AD6",
      pills: "#DD9AD6",
      filters: "#DD9AD6",
      detailActions: "#DD9AD6",
      ribbon: "#DD9AD6",
      title: "#DD9AD6",
      due: "#DD9AD6",
    },
  ],
  paths = [
    "M0 1C0 0 .5 0 1 0L23 0C23.5 0 24 0 24 1L24 37C24 38.3333 23.3833 38.7433 22.15 38.23L12 34 1.85 38.23C.616667 38.7433 0 38.3333 0 37Z",
    "M12 14.2L13.85 18.02 18 18.61 14.97 21.51 15.69 25.66 12 23.69 8.31 25.66 9.03 21.51 6 18.61 10.15 18.02Z",
    "M12 2.8L14.8 8.6 21.1 9.5 16.5 13.9 17.6 20.2 12 17.2 6.4 20.2 7.5 13.9 2.9 9.5 9.2 8.6Z",
    "M15.15,6.59 Q15.47,6.27 15.79,6.59 L17.41,8.21 Q17.73,8.53 17.41,8.85 L14.26,12 L17.41,15.15 Q17.73,15.47 17.41,15.79 L15.79,17.41 Q15.47,17.73 15.15,17.41 L12,14.26 L8.85,17.41 Q8.53,17.73 8.21,17.41 L6.59,15.79 Q6.27,15.47 6.59,15.15 L9.74,12 L6.59,8.85 Q6.27,8.53 6.59,8.21 L8.21,6.59 Q8.53,6.27 8.85,6.59 L12,9.74 Z",
  ]
const groceryStar =
  '<svg class="star" viewBox="0 0 24 24"><path fill="currentColor" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round" d="' +
  paths[2] +
  '"/></svg>'
const priorityRibbon =
  '<svg class="ribbon" viewBox="0 0 24 39"><path class="cloth" fill="var(--ribbon)" d="' +
  paths[0] +
  '"/><path class="shine" fill="var(--on-solid)" stroke="var(--on-solid)" stroke-linejoin="round" stroke-width=".9885" d="' +
  paths[1] +
  '"/></svg>'
const picoFace =
  '<svg class="face" viewBox="0 0 20 20" aria-label="Pico"><path d="M18.66 13q0 2-1.73 3l-5.2 3q-1.73 1-3.46 0l-5.2-3q-1.73-1-1.73-3l0-6q0-2 1.73-3l5.2-3q1.73-1 3.46 0l5.2 3q1.73 1 1.73 3z"/><rect/><rect/></svg>'
function tripFilm(host, stop) {
  const root = host.attachShadow({ mode: "open" })
  root.innerHTML = `<style>
*{box-sizing:border-box}body{margin:0;color:var(--fg-primary);background:#f2f2f2;font:14px -apple-system,BlinkMacSystemFont,Arial,sans-serif;overflow:hidden}button,select,input{font:inherit;color:inherit;cursor:pointer}button,select{border:0;background:none;border-radius:20px;padding:0 12px;height:36px;font-weight:550;display:flex;align-items:center;justify-content:center;gap:7px;white-space:nowrap}button:hover,select:hover{background:#0000000c}button:active{transform:scale(.95)}:focus-visible{outline:2px solid #d8453b}svg{display:block;flex:none}#dock button svg,.mic{width:19px;height:19px;fill:none;stroke:currentColor;stroke-width:1.75;stroke-linecap:round;stroke-linejoin:round}
#stage{position:absolute;inset:0;overflow:hidden;touch-action:none;user-select:none;background:var(--bg-base);color:var(--fg-primary)}
#list{position:absolute;transform-origin:0 0;font-family:ui-rounded,"SF Pro Rounded","Arial Rounded MT Bold",system-ui,sans-serif;font-size:15px;line-height:1.2;letter-spacing:.44px}
header{color:var(--title);height:46px;display:flex;align-items:center;padding:0 2px 10px;font-weight:700;font-size:30px;letter-spacing:.37px}#members{margin-left:auto;display:flex;align-items:center;letter-spacing:0}.person{display:block;width:28px;height:28px;border-radius:50%;box-shadow:0 0 0 2px var(--bg-base)}.second{margin-left:-5px}.veg{font:26px "Apple Color Emoji","Segoe UI Emoji",sans-serif;margin-right:8px}
.more{display:flex;margin-left:17px;color:var(--fg-secondary)}.more i{background:var(--fg-secondary);border-radius:50%;width:3px;height:3px}
#add,.row{position:absolute;left:0;width:100%;height:44px;border-radius:12px;background:var(--bg-raised);display:flex;align-items:center;padding-left:48px;white-space:nowrap}
#add{top:46px;color:var(--fg-secondary);background:var(--bg-sunken)}.plus{position:absolute;left:12px;top:12px;width:20px;height:20px}
#members{position:relative}
.person{position:relative}
#ann{z-index:1}
#bea{z-index:2}

.mic{position:absolute;right:11px;width:20px;height:20px;stroke-width:1.5}#add.focus{box-shadow:inset 0 0 0 1.5px var(--border-selected);background:var(--bg-raised)}#typing{color:var(--fg-primary)}#cursor{width:1.5px;height:18px;background:var(--solid-base)}
.row{top:98px}.box,.cross{position:absolute;width:18px;height:18px;left:13px;top:13px}.box{border-radius:5.25px;background:var(--fill-base)}.label{position:relative}.strike{position:absolute;height:1px;background:currentColor;top:50%;left:0;right:0;transform-origin:left}
.star{position:absolute;right:10.5px;top:12.5px;width:19px;height:19px;color:var(--fill-base)}.ribbon{position:absolute;right:8px;top:0;width:24px;height:39px;overflow:visible}.cloth{transform-origin:12px 0}.shine{transform-origin:12px 20px}.rule{position:absolute;left:8px;right:8px;height:1px;background:var(--border-subtle)}
#play{background:#292825;color:white;width:36px;padding:0;flex:none}#play svg{stroke:none;fill:currentColor;width:16px}#sound{padding:0 8px}#time{font-variant-numeric:tabular-nums;font-size:12px;white-space:nowrap;color:#595856;min-width:76px;text-align:center}#scrub{flex:1;min-width:32px;width:100%;appearance:none;height:26px;background:transparent;margin:0 8px}#scrub::-webkit-slider-runnable-track{height:4px;border-radius:4px;background:linear-gradient(to right,#e62e1e var(--progress),#deddda var(--progress))}#scrub::-webkit-slider-thumb{appearance:none;width:12px;height:12px;background:#e62e1e;margin-top:-4px;border-radius:50%}input{accent-color:#e62e1e}
#completed{position:absolute;left:4px;display:flex;align-items:center;gap:6px;color:var(--fg-secondary);font-size:13px;font-weight:600;height:42px}
#completed svg{width:12px;height:12px}
#cursor{display:none}
#members{flex:none}
#tripName{white-space:nowrap;letter-spacing:.37px}
#join{position:absolute;right:32px;z-index:3;display:flex}
.face{width:20px;height:20px;overflow:visible}
#join .face{width:29px;height:29px}
#join path{stroke:var(--bg-base);stroke-width:2.6;paint-order:stroke}
#tripRows .row{padding-right:44px}
.rowText{overflow:hidden;text-overflow:ellipsis}
#hero{display:block;position:absolute;top:98px;left:0;width:100%;background:var(--bg-raised);overflow:hidden;transform-origin:top left;z-index:4}
#taskTitle{position:absolute;line-height:24px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;letter-spacing:.44px}
#summary{position:absolute;display:flex;gap:8px;align-items:center;right:37.5px;top:11px;color:var(--fg-secondary);font-size:12px}
#whoRow{width:20px;height:20px;position:relative}
#whoRow>*{position:absolute;inset:0}
.human{border-radius:50%;width:20px;height:20px;display:block}
#stats{display:flex;gap:8px;align-items:center}
#stats svg{width:16px;height:16px}
#stats span{font-weight:500;display:flex;align-items:center;gap:2px;line-height:16px;height:22px}
#paper{position:absolute;inset:48px 12px 12px;font-size:14px;line-height:20px}
.pills{display:flex;gap:8px;margin-left:38px}
.pills>span{display:flex;height:28px;align-items:center;gap:6px;padding:0 10px;background:var(--bg-sunken);border-radius:8px;font-size:13px;font-weight:550;color:var(--fg-secondary)}
#who{color:var(--fg-primary);padding-left:6px}
#who .face,#who img{width:18px;height:18px}
#plan{margin-top:20px}
.sub{height:26px;line-height:22px;display:flex;align-items:center;position:relative;padding-left:38px}
.sub .box{top:4px;left:7px}
.sub .cross{top:0;left:0}
.sub span{position:relative}
#notes{margin:16px 0 0;display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:9px 10px}
#notes h2{grid-column:1/-1;margin:0 7px;font-size:16px;line-height:22px}
#notes p{margin:0;min-width:0}
#notes .comparison{grid-column:1/-1;margin:2px 7px 0}
#notes a{display:block;color:var(--fg-secondary);text-decoration:none;font-size:12px;line-height:16px;border-radius:12px}
#notes a:hover,#notes a:focus-visible{color:var(--solid-base)}
#notes .picture{position:relative;display:block;border-radius:12px;overflow:hidden;background:var(--bg-base)}
#notes .picture:after{content:"";position:absolute;inset:0;border-radius:inherit;box-shadow:inset 0 0 0 .5px #00000024}
#notes img{display:block;width:100%;height:144px;object-fit:cover}
#notes .caption{display:block;margin:6px 6px 0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.commentCard{transform-origin:50% 100%}
.commentCard{position:absolute;bottom:46px;left:0;width:100%;height:46px;display:flex;gap:10px;justify-content:flex-start;padding:0 11px;text-align:left;border-radius:11px;color:var(--fg-primary);background:var(--fill-base);box-shadow:0 2px 8px #0000000a;font-weight:500}
.commentCard .face{width:24px;height:24px}
.commentCard .copy{min-width:0;flex:1}
.commentCard .message{display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;font-size:13px;line-height:16px}
.commentCard small,.comment small{display:block;font-size:11px;line-height:14px;color:var(--fg-tertiary);margin-top:1px}
.commentCard small{color:var(--fg-secondary)}.comment small span{opacity:.7}
.commentCard b{font-size:11px;font-weight:700;line-height:24px;min-width:24px;text-align:center;padding:0 5px;border-radius:6px;background:var(--bg-base);color:var(--detailActions)}
#writing{touch-action:pan-y;position:absolute;inset:28px 0 58px;overflow:hidden;overflow-anchor:none}
#thread{position:absolute;top:100%;width:100%;padding-top:16px;border-top:.5px solid var(--border-subtle)}
.comment{display:flex;align-items:start;gap:8px;font-size:13.5px;line-height:19px}
.comment+.comment{margin-top:18px}
#controls{position:absolute;bottom:0;left:0;right:0;display:flex;gap:12px;color:var(--detailActions)}
#controls>div{height:36px;border-radius:10px;display:flex;align-items:center;justify-content:center;background:var(--bg-base);width:36px}
#controls>div:nth-child(2){flex:1;padding:0 12px 0 16px;justify-content:flex-start}
#controls svg{width:20px;height:20px}
#paper a{cursor:pointer}
#stage{--face:#8968df;--eyes:white}
#stage.dark{--face:#a792f2;--eyes:#1d2320}
#stage .face{fill:var(--face);stroke:none}
#stage .face rect{fill:var(--eyes)}
#paper{letter-spacing:.48px}
.pills>span,.commentCard .message,.comment,#controls{letter-spacing:.51px}
#summary,#notes .caption{letter-spacing:.54px}
#notes h2{letter-spacing:.41px}
.commentCard small,.commentCard b,.comment small{letter-spacing:.56px}
#departing{align-items:center;pointer-events:none;background:var(--bg-raised)}
#who{position:relative;transform-origin:10% 50%;z-index:2;white-space:nowrap;box-sizing:border-box}
#who> *{position:absolute;left:6px}
#who #whoName{left:30px}
#who #transfer{left:66px;color:var(--fg-secondary);overflow:visible}
#who #recipient{left:114px}
#decision img{width:24px;height:24px}
#decision{background:var(--bg-raised);pointer-events:none}
#draft{overflow:hidden;white-space:nowrap;justify-content:flex-start}
#draft.active{color:var(--fg-primary);box-shadow:inset 0 0 0 1.5px var(--border-selected)}
.active:after{content:"";height:16px;width:1.5px;background:var(--solid-base);margin-left:1px}
#mainBox svg,.checked svg{width:100%;height:100%;display:block}
#taskTitle{transform-origin:left center}
#completed{top:190px;left:10px;font-weight:550}
#decision{align-items:center}#list{isolation:isolate}#doneLine{pointer-events:none}#activeRows,#rules{position:absolute;top:0;width:100%} #stage{touch-action:pan-y;background:transparent}#list{cursor:default}#writing{touch-action:pan-y}</style><main id="stage" aria-label="Portugal road trip.">
<div id="list"><header><span class="veg" aria-hidden="true">🇵🇹</span><span id="tripName">Portugal road trip</span><div id="members"><img class="person " id="ann" alt="" src="/home/ann.jpg"><img class="person second" id="bea" alt="" src="/home/bea.jpg"><span class="more"><svg width="20" height="20" aria-hidden="true" viewBox="0 0 20 20" fill="currentColor" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path fill-rule="evenodd" d="M4.5 10a0.5 0.5 0 1 0 1 0 0.5 0.5 0 1 0-1 0z m5 0a0.5 0.5 0 1 0 1 0 0.5 0.5 0 1 0-1 0z m5 0a0.5 0.5 0 1 0 1 0 0.5 0.5 0 1 0-1 0z"/></svg></span></div></header><div id="add"><svg class="plus" width="20" height="20" aria-hidden="true" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path fill-rule="nonzero" d="M2.5 10h15m-7.5-7.5v15"/></svg><span id="typing"></span><i id="cursor"></i><span id="hint">Add a to-do…</span><svg class="mic" width="20" height="20" aria-hidden="true" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path fill-rule="nonzero" d="M10 1.5h0q3.3 0 3.3 3.3v4.4q0 3.3-3.3 3.3h0q-3.3 0-3.3-3.3v-4.4q0-3.3 3.3-3.3z m-7 7.5a7 7 0 0 0 14 0m-8.8 6.765q1.8 0.48 1.8 2.335v0.4m1.8-2.735q-1.8 0.48-1.8 2.335"/></svg></div></div></main>`
  const $ = (id) => root.getElementById(id),
    list = $("list"),
    stage = $("stage"),
    panel = { hidden: true }
  const camera = { selectedIndex: 0 }

  const agentEyes = (() => {
    const smoothstep = (a, b, x) => {
      const t = Math.min(Math.max((x - a) / (b - a), 0), 1)
      return t * t * (3 - 2 * t)
    }
    const mod = (a, b) => ((a % b) + b) % b
    const mix = (a, b, t) => a + (b - a) * t
    const dot = (cx, cy) => ({ cx, cy, halfWidth: 1.3, halfHeight: 1.3, radius: 1.3 })

    const QUEUED_LOOP = 4.6
    const WORKING_LOOP = 1.38

    // Still: two upright strokes (queued, or no status), or two dots (working).
    const stillEyes = (status) =>
      status === "working"
        ? [dot(7.35, 10), dot(12.65, 10)]
        : [7.35, 12.65].map((cx) => ({ cx, cy: 9.55, halfWidth: 0.95, halfHeight: 1.9, radius: 0.95 }))

    const glance = (t) => {
      const seconds = mod(t + 0.62, QUEUED_LOOP)
      const phase = (seconds * 2 * Math.PI) / QUEUED_LOOP
      const look = Math.sin(phase + 0.24 * Math.sin(2 * phase - 0.4))
      const lift = 0.88 * Math.sin(2 * phase - 0.58) + 0.38 * Math.cos(phase + 0.4)
      const blink = smoothstep(2.05, 2.135, seconds) * (1 - smoothstep(2.135, 2.265, seconds))
      const radius = mix(0.98, 0.57, blink)
      return [-1, 1].map((side) => {
        const interest = side * look
        const halfHeight = (0.95 + 0.23 * interest + 0.12 * lift) * (1 - blink)
        return {
          cx: 10 + 1.95 * look + side * 2.65,
          cy: 20 - (10.35 + lift + 0.25 * interest),
          halfWidth: 0.62 * blink + radius,
          halfHeight: halfHeight + radius,
          radius,
        }
      })
    }

    const swap = (t) => {
      const seconds = mod(t + 0.49, WORKING_LOOP)
      const angle = Math.PI * smoothstep(0, 0.87, seconds)
      const x = -2.65 * Math.cos(angle),
        y = 3.35 * Math.sin(angle)
      return [dot(10 + x, 10 - y), dot(10 - x, 10 + y)]
    }

    // The two eyes t seconds in ("queued", "working" or null), phase (0..1) of a loop further on.
    const eyes = (status, t, reducedMotion, phase = 0) => {
      if (!status || reducedMotion) return stillEyes(status)
      return status === "working" ? swap(t + phase * WORKING_LOOP) : glance(t + phase * QUEUED_LOOP)
    }

    return eyes
  })()
  const face = picoFace
  const human = '<img class="human" src="' + $("ann").src + '" alt="Me">'
  const starIcon = groceryStar
  const calendar =
    '<svg width="16" height="16" aria-hidden="true" viewBox="0 0 16 16" stroke-width="1.25" stroke-linecap="round" stroke-linejoin="round"><path transform="translate(0 0)" stroke="currentColor" fill="none" d="M4.4 3.2h7.2q2.4 0 2.4 2.4v6.4q0 2.4-2.4 2.4h-7.2q-2.4 0-2.4-2.4v-6.4q0-2.4 2.4-2.4z m0.4-1.6v1.6m6.4-1.6v1.6m-9.2 2.4c0 0.84 0.68 1.2 2 1.2h8c1.32 0 2-0.36 2-1.2"/></svg>'
  const names = ["Find dog-friendly accommodation", "Compare ferry connections"]
  const plan = ["Find a sheltered beach", "Look for a lagoon stop", "Compare the two options"]
  $("members").insertAdjacentHTML("beforeend", '<div id="join">' + face + "</div>")
  list.insertAdjacentHTML(
    "beforeend",
    `
<div id="tripRows"><div id="activeRows">
 ${names.map((n, i) => '<div class="row" style="top:' + (144 + 46 * i) + 'px"><i class="box"></i><span class="rowText">' + n + "</span>" + starIcon + "</div>").join("")}
</div><div id="rules"> ${[1, 1, 1, 1, 1, 0.72, 0.36, 0.15].map((v, i) => '<div class="rule" style="top:' + (281 + i * 46) + "px;opacity:" + v + '"></div>').join("")}
</div></div>
<article id="hero"><i class="box" id="mainBox"></i><div id="taskTitle">Research coastal beaches<i class="strike" id="doneLine"></i></div>${starIcon}
<div id="summary"><div id="stats"><span><svg width="16" height="16" aria-hidden="true" viewBox="0 0 16 16" stroke="currentColor" fill="none" stroke-width="1.25" stroke-linecap="round" stroke-linejoin="round"><path transform="translate(0 0)" d="M5.5 2h5c2.18 0 3.5 1.32 3.5 3.5v5c0 2.18-1.32 3.5-3.5 3.5h-5c-2.18 0-3.5-1.32-3.5-3.5v-5c0-2.18 1.32-3.5 3.5-3.5z"/><path transform="translate(2 2)" d="M3.85 3.85l4.3 4.3m0-4.3l-4.3 4.3"/></svg>3/3</span><span>${commentMetadataIcon}<span id="commentTotal">2</span></span></div><div id="whoRow">${face}${human}</div></div>
<div id="paper">
<div class="pills"><span>${calendar}When</span><span id="who">${face}${human}<span id="whoName">Pico</span><svg id="transfer" width="17" height="16" viewBox="0 0 17 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M1 8h14m-5-5 5 5-5 5"/></svg><span id="recipient">Me</span></span></div>
<div id="writing"><div id="plan">${plan.map((title) => '<div class="sub"><i class="box"><svg class="cross" viewBox="0 0 24 24"><path fill="var(--on-solid)" d="' + paths[3] + '"/></svg></i><span>' + title + '<i class="strike"></i></span></div>').join("")}</div>
<div id="notes"><h2>Silver Coast stops</h2>
<p><a href="https://www.visitportugal.com/en/content/praia-de-sao-martinho-do-porto" target="_blank" rel="noopener"><span class="picture"><img src="/home/bay.jpg" alt=""></span><span class="caption">São Martinho do Porto</span></a></p>
<p><a href="https://www.visitportugal.com/en/node/141386" target="_blank" rel="noopener"><span class="picture"><img src="/home/lagoon.jpg" alt=""></span><span class="caption">Foz do Arelho</span></a></p>
<p class="comparison">São Martinho has a sheltered bay. At Foz do Arelho, you can walk from the ocean to the lagoon.</p></div>
<div id="thread">
<div class="comment">${face}<div>I’ll compare two Silver Coast stops.<small>Pico <span>Ann</span> · Just now</small></div></div>
<div class="comment" id="reply">${face}<div>I’d pick Foz do Arelho. What do you think?<small>Pico <span>Ann</span> · Just now</small></div></div>
</div></div>
<div class="commentCard" id="departing" aria-hidden="true">${face}<span class="copy"><span class="message">I’ll compare two Silver Coast stops.</span><small>Pico <span>Ann</span></small></span></div>
<button class="commentCard" id="latest" aria-label="Show comments">${face}<span class="copy"><span class="message" id="message"></span><small>Pico <span>Ann</span></small></span><b id="moreCount">2</b></button>
<div id="controls"><div><svg width="20" height="20" aria-hidden="true" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path fill-rule="nonzero" d="M2.5 10h15m-7.5-7.5v15"/></svg></div><div id="draft">Add a comment…</div><div aria-label="To-do options"><svg width="20" height="20" aria-hidden="true" viewBox="0 0 20 20" fill="currentColor" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path fill-rule="evenodd" d="M4.5 10a0.5 0.5 0 1 0 1 0 0.5 0.5 0 1 0-1 0z m5 0a0.5 0.5 0 1 0 1 0 0.5 0.5 0 1 0-1 0z m5 0a0.5 0.5 0 1 0 1 0 0.5 0.5 0 1 0-1 0z"/></svg></div></div>
</div></article>`,
  )
  function drawEyes(svg, status, seconds) {
    const pair = agentEyes(status, seconds, false)
    svg.querySelectorAll("rect").forEach((el, i) => {
      const { cx, cy, halfWidth: w, halfHeight: h, radius } = pair[i]
      for (const [k, v] of Object.entries({ x: cx - w, y: cy - h, width: 2 * w, height: 2 * h, rx: radius }))
        el.setAttribute(k, v)
    })
  }
  list.querySelectorAll(".face").forEach((svg) => drawEyes(svg, null, 0))
  const steps = [8.86, 10.36, 11.92]
  const cuts = [0, 0, 2.5, 5.6, 8.52, 13.55, 18.18, 21.32, 24.25, 31]
  const params = { Zoom: 1, Horizontal: 0, Vertical: 0 }
  const clamp = (x) => Math.min(1, Math.max(0, x)),
    mix = (a, b, k) => a + (b - a) * k
  function ease(x, a, b) {
    let v = clamp((x - a) / (b - a))
    return v * v * v * (10 + v * (-15 + 6 * v))
  }
  function out(x, a, b) {
    return 1 - (1 - clamp((x - a) / (b - a))) ** 3
  }
  function track(x, ...keys) {
    for (let i = 2; i < keys.length; i += 2)
      if (x < keys[i]) return mix(keys[i - 1], keys[i + 1], out(x, keys[i - 2], keys[i]))
    return keys.at(-1)
  }
  let t = 0,
    playing = false,
    loop = true,
    ctx,
    audible = false,
    previous = performance.now()
  if (!playing) t = 17
  const px = (n) => n + "px"
  const scale = (n) => "scale(" + n + ")"
  const popAt = (start) => track(t - start, 0, 0, 0.2, 1.065, 0.33, 0.985, 0.45, 1)
  const show = (el, v) => {
    el.style.opacity = v
    el.style.pointerEvents = v > 0.95 ? "auto" : "none"
  }
  const hero = $("hero"),
    title = $("taskTitle"),
    paper = $("paper"),
    summary = $("summary")
  const subrows = Array.from($("plan").children),
    notes = Array.from($("notes").children)
  const baseElements = [list.querySelector("header"), $("add"), $("tripRows")]
  const smallFace = $("whoRow").querySelector(".face"),
    pillFace = $("who").querySelector(".face")
  const reviewer = $("who").querySelector("img"),
    reviewRow = $("whoRow").querySelector("img")
  let threadOpen = false
  function setThread(open) {
    threadOpen = open
    stage.style.touchAction = "pan-y"
    const writing = $("writing")
    writing.style.overflowY = open ? "auto" : "hidden"
    render()
    writing.scrollTo({ top: open ? writing.scrollHeight : 0, behavior: open ? "smooth" : "instant" })
  }
  $("latest").onclick = () => {
    stop()
    setThread(true)
  }
  $("writing").onscroll = () => {
    if (threadOpen && $("writing").scrollTop < 1) setThread(false)
  }
  const answer = "Let’s go with Foz do Arelho!"
  list.insertAdjacentHTML("beforeend", '<div id="completed">Hide completed</div>')
  const xmark = '<svg viewBox="0 0 24 24"><path fill="var(--on-solid)" d="' + paths[3] + '"/></svg>'
  $("mainBox").insertAdjacentHTML("beforeend", xmark)
  $("thread").insertAdjacentHTML(
    "beforeend",
    '<div class="comment" id="myReply">' +
      human +
      "<div>" +
      answer +
      "<small>Me · Just now</small></div></div>",
  )
  $("latest").insertAdjacentHTML(
    "afterend",
    '<div id="decision" class="commentCard">' +
      human +
      '<span class="copy"><span class="message">' +
      answer +
      "</span><small>Me</small></span><b>3</b></div>",
  )
  function finale(W, view, width, z, cy, open) {
    const typed = clamp((t - 18.38) / 1.44),
      send = ease(t, 19.96, 20.42),
      done = t >= 21.57,
      close = ease(t, 22.26, 23.1)
    const draft = $("draft"),
      active = t >= 18.28 && t < 20
    draft.classList.toggle("active", active)
    draft.textContent = active ? answer.slice(0, Math.floor(answer.length * typed)) : "Add a comment…"
    $("myReply").style.display = t >= 20 ? "flex" : "none"
    const decision = $("decision")
    decision.style.display = threadOpen || t < 19.96 ? "none" : "flex"
    decision.style.opacity = send
    decision.style.transform = "translateY(" + px((1 - send) * 36) + ")"
    if (t >= 19.96) {
      $("latest").style.opacity = 1 - send
      $("latest").style.transform = "translateY(" + px(-18 * send) + ") " + scale(1 - 0.08 * send)
    }
    $("commentTotal").textContent = t >= 20 ? "3" : "2"
    const checked = $("mainBox")
    checked.style.background = done ? "var(--solid-base)" : "var(--fill-base)"
    checked.style.transform = scale(track(t, 21.48, 1, 21.57, 0.82, 21.7, 1.13, 21.87, 1))
    checked.querySelector("svg").style.opacity = out(t, 21.57, 21.74)
    title.style.color = done ? "var(--fg-secondary)" : "var(--fg-primary)"
    $("doneLine").style.transform = "scaleX(" + out(t, 21.61, 21.92) + ")"
    const fall = ease(t, 23.25, 23.94)
    const end = ease(t, 30.36, 31)
    hero.style.top = px(98 * (1 - open) + 134 * fall)
    hero.style.transform = scale(1 + 0.025 * Math.sin(Math.PI * fall))
    hero.style.boxShadow = "0 4px 14px rgba(0,0,0," + 0.11 * Math.sin(Math.PI * fall) + ")"
    $("activeRows").style.transform = "translateY(" + px(-46 * fall) + ")"
    $("rules").style.opacity = 1 - ease(t, 24.1, 24.54)
    $("rules").style.height = "375px"
    $("rules").style.overflow = "hidden"
    $("rules").style.transform = "translateY(" + px(42 * fall) + ")"
    $("completed").style.opacity = fall
    const center = cy - 30 * ease(t, 23.22, 24.48)
    const x = W * (0.5 + params.Horizontal / 100) - (width * z) / 2
    const y = view * (0.5 + params.Vertical / 100) - center * z
    list.style.transform = "translate(" + px(x) + "," + px(y) + ") " + scale(z)
    list.style.opacity = (playing ? ease(t, 0, 0.5) : 1) * (1 - end)
  }

  function render() {
    let W = host.clientWidth,
      H = host.clientHeight + 82
    if (!panel.hidden) {
      if (W <= 720) H -= panel.offsetHeight + 18
      else W -= 296
    }
    const view = Math.max(84, H - 82),
      width = Math.max(360, Math.min(444, W * 0.86))
    list.style.width = px(width)
    $("tripName").style.fontSize = px(Math.min(30, (width - 116) / 8.6))

    const join = out(t, 1.05, 1.36),
      assigned = popAt(3.12),
      back = ease(t, 15.52, 16.14)
    const open = ease(t, 5.75, 6.65) * (1 - ease(t, 22.26, 23.1))
    const inside = ease(open, 0.42, 0.98)

    const focus = ease(t, 15.02, 15.8) * (1 - ease(t, 17.26, 18.18))
    const expand = ease(t, 15.36, 15.98),
      settle = ease(t, 16.74, 17.35)

    const cardHeight = width < 405 ? 586 : 568
    const base = Math.min((W * 0.9) / width, view / (375 + 65 * ease(t, 22, 24)), 2.1)
    const fit = Math.min((W * 0.92) / width, view / (cardHeight + 26), 2.1)
    const emphasis = camera.selectedIndex === 0 ? 1 : 0
    const closer = emphasis * ease(t, 2.31, 3) * (1 - ease(t, 4.95, 5.7))
    // Zoom around the assignment pill while keeping the bottom corners visible.
    const anchor = 62
    const roomBelow = (view - fit * cardHeight) / 2 - 6 * fit
    const push =
      focus *
      emphasis *
      Math.max(0, Math.min(fit * 0.055, roomBelow / (cardHeight - anchor), (W * 0.97) / width - fit))
    const z =
      (push + mix(base, fit, open) + closer * Math.min(base * 0.05, (W * 0.96) / width - base)) * params.Zoom
    const cy = mix(170 - closer * 16, cardHeight / 2, open) - (push * (cardHeight / 2 - anchor)) / z
    list.style.transform =
      "translate(" +
      px(W * (0.5 + params.Horizontal / 100) - (width * z) / 2) +
      "," +
      px(view * 0.5 + (H * params.Vertical) / 100 - cy * z) +
      ") scale(" +
      z +
      ")"
    list.style.opacity = (playing ? ease(t, 0, 0.5) : 1) * (1 - ease(t, 22.5, 23))
    baseElements.forEach((el) => show(el, 1 - ease(open, 0, 0.48)))
    const pulse = 1 + 0.095 * Math.sin(Math.PI * ease(t, 2.96, 3.37))
    $("join").style.transform = scale(popAt(1.05) * pulse)
    $("ann").style.transform = $("bea").style.transform = "translateX(" + px(-18 * join) + ")"
    const status = t < 4.7 ? "queued" : "working"
    drawEyes(smallFace, status, t - (status === "queued" ? 3.12 : 4.7))
    drawEyes(pillFace, status, t - 4.7)
    smallFace.style.transform = scale(assigned * (1 - back))
    reviewRow.style.transform = scale(back)
    show($("stats"), Number(t > 16.14))
    hero.style.top = px(98 * (1 - open))
    hero.style.height = px(mix(44, cardHeight, open))
    hero.style.borderRadius = px(mix(12, 16, open))
    const mark = $("mainBox").style,
      star = hero.querySelector(".star").style
    mark.top = mark.left = px(mix(13, 18, open))
    mark.width = mark.height = px(18 + 2 * open)
    hero.querySelector(".star path").setAttribute("stroke-width", 1.8 - 0.3 * open)
    star.top = px(12.5 + 3.5 * open)
    star.right = px(10.5 + 5.5 * open)
    star.width = star.height = px(19 + 5 * open)
    title.style.left = px(48 + 2 * open)
    title.style.top = px(10 + 6 * open)
    title.style.fontSize = px(mix(width < 374 ? 14.5 : 15, 18, open))
    title.style.letterSpacing = px(0.44 - 0.07 * open)
    title.style.fontWeight = Math.round(500 + 200 * open)
    title.style.maxWidth = px(mix(width - (t > 15 ? 188 : 120), width - 104, open))
    show(summary, 1 - ease(open, 0, 0.25))
    show(paper, inside)
    // The chip expands in place, holds both identities, then resolves to the reviewer.
    const chip = $("who"),
      arrow = $("transfer"),
      recipient = $("recipient")
    const pass = ease(t, 15.56, 15.99) * (1 - ease(t, 16.74, 17.07))
    const leaving = ease(t, 16.74, 17.1),
      reach = 84 * (1 - settle)
    chip.style.width = px(70 + 78 * expand - 90 * settle)
    chip.style.transform = scale(1 + 0.14 * focus)
    pillFace.style.opacity = $("whoName").style.opacity = 1 - leaving
    pillFace.style.transform = scale(1 - 0.42 * leaving)
    $("whoName").style.transform = "translateX(" + px(-9 * leaving) + ")"
    arrow.style.opacity = pass
    arrow.style.transform = "translateX(" + px(-7 * (1 - pass) - 16 * settle) + ")"
    reviewer.style.opacity = recipient.style.opacity = back
    reviewer.style.transform =
      "translateX(" +
      px(reach) +
      ") scale(" +
      track(t, 15.67, 0, 16.09, 1.24, 16.32, 1, 16.87, 1, 17.33, 1.1, 17.56, 1) +
      ")"
    recipient.style.transform = "translateX(" + px(reach - 84 + 5 * (1 - back)) + ")"
    subrows.forEach((r, i) => {
      const progress = ease(t, 7.08 + i * 0.38, 7.48 + i * 0.38),
        d = t - steps[i]
      show(r, progress)
      r.style.transform = "translateY(" + px((1 - progress) * 5) + ")"
      const box = r.querySelector(".box")
      box.style.background = d < 0 ? "var(--fill-base)" : "var(--solid-base)"
      box.style.transform = scale(track(d, 0, 1, 0.065, 0.82, 0.18, 1.08, 0.32, 1))
      r.querySelector(".cross").style.opacity = out(d, 0.05, 0.14)
      r.querySelector(".strike").style.transform = "scaleX(" + out(d, 0.08, 0.32) + ")"
      r.style.color = d < 0 ? "var(--fg-primary)" : "var(--fg-tertiary)"
    })
    const writing = [9.0, 9.29, 10.59, 12.12]
    notes.forEach((el, i) => {
      const v = ease(t, writing[i], writing[i] + 0.57)
      show(el, v)
      el.style.transform = "translateY(" + px(5 * (1 - v)) + ")"
      if (i === 1 || i === 2) el.querySelector("a").tabIndex = v === 1 && inside === 1 ? 0 : -1
    })
    const latest = $("latest"),
      secondComment = t >= 13.63
    const recommendation =
      matchMedia("(max-width:760px),(max-aspect-ratio:4/5)").matches && width < 405
        ? "I’d pick Foz do Arelho. Thoughts?"
        : "I’d pick Foz do Arelho. What do you think?"
    const replyText = $("reply").lastElementChild.firstChild
    if (replyText.textContent !== recommendation) replyText.textContent = recommendation
    $("message").textContent = secondComment ? recommendation : "I’ll compare two Silver Coast stops."
    $("moreCount").hidden = !secondComment
    $("reply").hidden = !secondComment
    $("reply").style.display = secondComment ? "flex" : "none"
    const arrival = out(t, 6.53, 7.03)
    const old = $("departing"),
      exit = ease(t, 13.63, 14.15)
    old.style.display = secondComment && exit < 1 && !threadOpen ? "flex" : "none"
    old.style.opacity = 1 - ease(t, 13.65, 14.09)
    old.style.transform = "translateY(" + px(-21 * exit) + ") scale(" + (1 - 0.095 * exit) + ")"
    const enter = out(t, 13.69, 14.28)
    const lift = secondComment ? 36 * (1 - enter) : 12 * (1 - arrival)
    latest.style.transform =
      "translateY(" + px(lift) + ") " + scale(secondComment ? 0.96 + 0.04 * enter : 0.98 + 0.02 * arrival)
    latest.style.opacity = secondComment ? ease(t, 13.69, 14.04) : ease(t, 6.53, 6.9)
    latest.style.backgroundColor = secondComment && enter < 1 ? "var(--bg-raised)" : ""
    $("moreCount").style.transform = scale(track(t, 14.03, 0, 14.23, 1.13, 14.43, 1))
    latest.style.pointerEvents = arrival > 0.95 ? "auto" : "none"
    latest.tabIndex = inside === 1 && arrival > 0.95 ? 0 : -1
    latest.hidden = threadOpen
    latest.style.display = threadOpen ? "none" : "flex"
    $("thread").style.visibility = threadOpen ? "visible" : "hidden"
    finale(W, view, width, z, cy, open)
  }

  root.querySelector(".more")?.remove()
  $("join").style.right = "-4px"
  $("completed").innerHTML =
    '<svg viewBox="0 0 12 12"><path d="M2 4l4 4 4-4" stroke="currentColor" fill="none" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>Completed'
  return {
    draw(time) {
      t = time
      render()
    },
    reset() {
      if (threadOpen) setThread(false)
    },
    root,
  }
}
