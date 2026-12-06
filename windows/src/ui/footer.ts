// The footer along the bottom of each window: the running version, a new
// version when there is one, the model the LLM integration uses
// (optional), then CPU, memory, network and the time. Settings > Footer
// turns it off; while it is off, or the window is minimized, nothing is
// sampled.
import { formatMemory, formatPercent, formatRate, formatTime } from "../core/footer";
import { api, type FooterStatus, type Settings } from "../ipc";
import { h } from "./dom";

const SAMPLE_MS = 2000;
const MODEL_MS = 60_000;

export class Footer {
  readonly el: HTMLDivElement;
  private update: HTMLButtonElement;
  private model: HTMLSpanElement;
  private cpu: HTMLSpanElement;
  private memory: HTMLSpanElement;
  private network: HTMLSpanElement;
  private time: HTMLSpanElement;
  private sampling: number | null = null;
  private modelTimer: number | null = null;
  private settings: Settings;

  constructor(settings: Settings, current: string, private install: (version: string) => void) {
    this.settings = settings;
    const running = h("span", { class: "footer-item", text: `v${current}` });
    running.title = `ghostgrid ${current}`;
    this.update = h("button", { class: "footer-update hidden" });
    this.model = h("span", { class: "footer-item hidden" });
    this.cpu = item("CPU");
    this.memory = item("MEM", "Memory in use, of the PC's total");
    this.network = item("NET", "Network: received and sent per second, physical adapters");
    this.time = h("span", { class: "footer-item" });
    this.cpu.title = "CPU, all cores";
    this.el = h("div", { class: "footer" }, running, this.update, this.model, h("span", { class: "footer-spacer" }), this.cpu, this.memory, this.network, this.time);
    document.addEventListener("visibilitychange", () => this.apply(this.settings));
    this.apply(settings);
  }

  /** Shows or hides the footer and the model as Settings say. */
  apply(settings: Settings) {
    this.settings = settings;
    const show = settings.showFooter && document.visibilityState === "visible";
    this.el.classList.toggle("hidden", !settings.showFooter);
    if (show && this.sampling === null) {
      void this.sample();
      this.sampling = window.setInterval(() => void this.sample(), SAMPLE_MS);
    } else if (!show && this.sampling !== null) {
      window.clearInterval(this.sampling);
      this.sampling = null;
    }
    const wantsModel = show && settings.llmEnabled && settings.footerShowsModel;
    if (this.modelTimer !== null) {
      window.clearInterval(this.modelTimer);
      this.modelTimer = null;
    }
    if (wantsModel) {
      void this.lookUpModel();
      this.modelTimer = window.setInterval(() => void this.lookUpModel(), MODEL_MS);
    } else {
      this.model.classList.add("hidden");
    }
  }

  private async sample() {
    this.time.textContent = formatTime(new Date());
    this.time.title = new Date().toLocaleString();
    let status: FooterStatus;
    try {
      status = await api.footerStatus();
    } catch {
      return;
    }
    setValue(this.cpu, status.cpu === null ? "-" : formatPercent(status.cpu));
    setValue(this.memory, status.memoryUsed === null || status.memoryTotal === null ? "-" : formatMemory(status.memoryUsed, status.memoryTotal));
    setValue(this.network, status.netReceived === null || status.netSent === null ? "-" : `↓${formatRate(status.netReceived)} ↑${formatRate(status.netSent)}`);
    const version = status.update;
    this.update.classList.toggle("hidden", !version);
    if (version && this.update.dataset.version !== version) {
      this.update.dataset.version = version;
      this.update.textContent = `⬇ ghostgrid ${version} available`;
      this.update.title = `Install ghostgrid ${version}. Your shells keep running through the update.`;
      this.update.onclick = () => this.install(version);
    }
  }

  private async lookUpModel() {
    try {
      const model = await api.footerModel();
      this.model.classList.toggle("hidden", !model);
      this.model.classList.remove("dim");
      this.model.textContent = model ? `✦ ${model}` : "";
      this.model.title = "The model LLM integration asks (Settings > LLM integration)";
    } catch (e) {
      this.model.classList.remove("hidden");
      this.model.classList.add("dim");
      this.model.textContent = "✦ no model";
      this.model.title = String(e);
    }
  }
}

function item(label: string, title?: string): HTMLSpanElement {
  const el = h("span", { class: "footer-item" }, h("span", { class: "footer-label", text: label }), h("span", { class: "footer-value", text: "-" }));
  if (title) el.title = title;
  return el;
}

function setValue(item: HTMLSpanElement, text: string) {
  const value = item.querySelector(".footer-value");
  if (value && value.textContent !== text) value.textContent = text;
}
