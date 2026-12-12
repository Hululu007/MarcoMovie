package com.pilipala.marcomovie;

import java.util.concurrent.Executor;

/**
 * A burst of libmpv property events needs at most one running and one trailing read. Requests may
 * come from the native observer. Only the UI thread invalidates, closes or publishes. Never hold
 * this monitor while calling libmpv or notifying the UI.
 */
final class MpvOutputRefresh {
    interface Reader {
        /** Read native properties on the lifecycle worker; return UI-only work, or null. */
        Runnable read();
    }

    private final Executor worker;
    private final Executor ui;
    private final Reader reader;
    private int epoch;
    private boolean running;
    private boolean pending;
    private boolean closed;

    MpvOutputRefresh(Executor worker, Executor ui, Reader reader) {
        this.worker = worker;
        this.ui = ui;
        this.reader = reader;
    }

    void request() {
        final int token;
        synchronized (this) {
            if (closed) return;
            if (running) {
                pending = true;
                return;
            }
            running = true;
            token = epoch;
        }
        worker.execute(
                () -> {
                    Runnable result = null;
                    try {
                        if (current(token)) result = reader.read();
                    } finally {
                        final Runnable publish = result;
                        ui.execute(() -> complete(token, publish));
                    }
                });
    }

    private synchronized boolean current(int token) {
        return !closed && epoch == token;
    }

    private void complete(int token, Runnable publish) {
        try {
            if (publish != null && current(token)) publish.run();
        } finally {
            boolean again;
            synchronized (this) {
                running = false;
                again = pending && !closed;
                pending = false;
            }
            if (again) request();
        }
    }

    synchronized void invalidate() {
        epoch++;
        pending = false;
    }

    synchronized void close() {
        closed = true;
        pending = false;
    }
}
