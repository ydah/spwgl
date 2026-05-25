// SPDX-License-Identifier: MIT

export class InputState {
  readonly keys = new Set<string>();
  readonly pressed = new Set<string>();
  mouseX = 0;
  mouseY = 0;

  attach(target: Window): void {
    target.addEventListener("keydown", (event) => {
      if (!this.keys.has(event.code)) this.pressed.add(event.code);
      this.keys.add(event.code);
    });
    target.addEventListener("keyup", (event) => {
      this.keys.delete(event.code);
    });
    target.addEventListener("pointermove", (event) => {
      this.mouseX = event.clientX;
      this.mouseY = event.clientY;
    });
  }

  endFrame(): void {
    this.pressed.clear();
  }
}

