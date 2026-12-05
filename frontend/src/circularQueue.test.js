import { describe, it, expect } from 'vitest';
import { CircularQueue } from './circularQueue.js';

describe('CircularQueue', () => {
  it('dequeues in FIFO order', () => {
    const q = new CircularQueue(4);
    q.enqueue('a');
    q.enqueue('b');
    q.enqueue('c');

    expect(q.dequeue()).toBe('a');
    expect(q.dequeue()).toBe('b');
    expect(q.dequeue()).toBe('c');
    expect(q.isEmpty()).toBe(true);
  });

  it('reports false when enqueuing without overwrite', () => {
    const q = new CircularQueue(3);
    expect(q.enqueue('a')).toBe(false);
    expect(q.enqueue('b')).toBe(false);
  });

  it('discards the oldest element on overflow and reports true', () => {
    const q = new CircularQueue(3);
    q.enqueue('a');
    q.enqueue('b');
    q.enqueue('c');
    expect(q.isFull()).toBe(true);

    expect(q.enqueue('d')).toBe(true);

    expect(q.dequeue()).toBe('b');
    expect(q.dequeue()).toBe('c');
    expect(q.dequeue()).toBe('d');
    expect(q.isEmpty()).toBe(true);
  });

  it('keeps the newest N elements and never dequeues null after repeated overflow', () => {
    const q = new CircularQueue(3);
    for (let i = 0; i < 20; i++) {
      q.enqueue(i);
    }

    const drained = [];
    while (!q.isEmpty()) {
      drained.push(q.dequeue());
    }

    expect(drained).toEqual([17, 18, 19]);
    expect(drained).not.toContain(null);
  });

  it('preserves order across interleaved enqueue/dequeue with wraparound', () => {
    const q = new CircularQueue(4);
    q.enqueue(1);
    q.enqueue(2);
    q.enqueue(3);
    expect(q.dequeue()).toBe(1); // front advances, rear wraps later
    q.enqueue(4);
    q.enqueue(5);
    q.enqueue(6); // overwrite -> drops 2

    expect(q.dequeue()).toBe(3);
    expect(q.dequeue()).toBe(4);
    expect(q.dequeue()).toBe(5);
    expect(q.dequeue()).toBe(6);
    expect(q.isEmpty()).toBe(true);
  });

  it('handles a size-1 queue', () => {
    const q = new CircularQueue(1);
    q.enqueue('x');
    expect(q.isFull()).toBe(true);
    expect(q.enqueue('y')).toBe(true);
    expect(q.dequeue()).toBe('y');
    expect(q.isEmpty()).toBe(true);
  });

  it('returns null when dequeuing an empty queue', () => {
    const q = new CircularQueue(2);
    expect(q.dequeue()).toBeNull();
  });

  it('transitions isEmpty/isFull correctly', () => {
    const q = new CircularQueue(2);
    expect(q.isEmpty()).toBe(true);
    expect(q.isFull()).toBe(false);

    q.enqueue('a');
    expect(q.isEmpty()).toBe(false);
    expect(q.isFull()).toBe(false);

    q.enqueue('b');
    expect(q.isFull()).toBe(true);

    q.dequeue();
    expect(q.isFull()).toBe(false);

    q.dequeue();
    expect(q.isEmpty()).toBe(true);
    expect(q.isFull()).toBe(false);
  });
});
