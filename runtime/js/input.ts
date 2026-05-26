// SPDX-License-Identifier: MIT

export interface TouchPoint {
  readonly id: number;
  readonly x: number;
  readonly y: number;
}

export class InputState {
  readonly keys = new Set<string>();
  readonly pressed = new Set<string>();
  touches: TouchPoint[] = [];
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
    const updateTouches = (event: TouchEvent): void => {
      this.touches = Array.from(event.touches).map((touch) => ({
        id: touch.identifier,
        x: touch.clientX,
        y: touch.clientY
      }));
    };
    target.addEventListener("touchstart", updateTouches);
    target.addEventListener("touchmove", updateTouches);
    target.addEventListener("touchend", updateTouches);
    target.addEventListener("touchcancel", updateTouches);
  }

  endFrame(): void {
    this.pressed.clear();
  }
}
