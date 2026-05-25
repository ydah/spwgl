// SPDX-License-Identifier: MIT

export class AudioRuntime {
  private readonly context = new AudioContext();
  private readonly buffers = new Map<number, AudioBuffer>();
  private nextId = 1;

  async load(url: string): Promise<number> {
    const response = await fetch(url);
    const data = await response.arrayBuffer();
    const buffer = await this.context.decodeAudioData(data);
    const id = this.nextId;
    this.nextId += 1;
    this.buffers.set(id, buffer);
    return id;
  }

  play(id: number, loop: boolean, volume: number): void {
    const buffer = this.buffers.get(id);
    if (!buffer) return;

    const source = this.context.createBufferSource();
    const gain = this.context.createGain();
    source.buffer = buffer;
    source.loop = loop;
    gain.gain.value = volume;
    source.connect(gain);
    gain.connect(this.context.destination);
    source.start();
  }
}

