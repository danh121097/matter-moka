//! The async runtime Matter Moka's plain-Rust crates run on: tokio on the
//! desktop, the browser's event loop on the web.
//!
//! On the web, tokio's scheduler still runs tasks (a [`tokio::task::LocalSet`]
//! that [`run_local`] drives from the browser), but tokio's timers have no
//! driver there, so every sleep, timeout and interval in Matter Moka goes through
//! this module instead of `tokio::time`. Futures here are `Send` on both
//! targets, so code using them compiles the same way for each.

use std::{future::Future, time::Duration};

/// A point on the monotonic clock that [`sleep_until`] and [`Interval`]
/// understand. tokio's on the desktop, so paused-time tests still work.
pub use tokio::time::Instant;

/// The wall clock, which `std::time::SystemTime` does not provide in the
/// browser.
pub use web_time::{SystemTime, UNIX_EPOCH};

/// A boxed future that is `Send` where tasks can move between threads (the
/// desktop) and not on the web, where browser handles are tied to the page.
pub type BoxFuture<'a, T> = futures_util::future::BoxFuture<'a, T>;

/// `Send` on the desktop; nothing on the web. See [`BoxFuture`].
pub trait MaybeSend: Send {}
impl<T: Send> MaybeSend for T {}

/// [`timeout`] ran out before the future finished.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Elapsed;

/// Spawns a future on the current runtime. On the desktop it may run on any
/// thread; on the web it runs on the page's event loop, inside [`run_local`],
/// because browser fetch futures are not `Send`.
pub use tokio::spawn;


/// Resolves after `duration`.
pub fn sleep(duration: Duration) -> impl Future<Output = ()> + Send {
    tokio::time::sleep(duration)
}


/// Resolves at `deadline`, or at once if it has passed.
pub fn sleep_until(deadline: Instant) -> impl Future<Output = ()> + Send {
    {
        tokio::time::sleep_until(deadline)
    }
}

/// Runs `future` for at most `duration`.
pub async fn timeout<F: Future>(duration: Duration, future: F) -> Result<F::Output, Elapsed> {
    {
        tokio::time::timeout(duration, future)
            .await
            .map_err(|_| Elapsed)
    }
}

/// Ticks every `period`. A tick that comes late moves the ones after it
/// back, rather than firing several at once (tokio's
/// `MissedTickBehavior::Delay`).
#[derive(Debug)]
pub struct Interval {
    inner: tokio::time::Interval,
}

impl Interval {
    /// Waits for the next tick and returns when it was due.
    pub async fn tick(&mut self) -> Instant {
        {
            self.inner.tick().await
        }
    }
}

/// An [`Interval`] whose first tick is at once.
pub fn interval(period: Duration) -> Interval {
    interval_at(Instant::now(), period)
}

/// An [`Interval`] whose first tick is at `start`.
pub fn interval_at(start: Instant, period: Duration) -> Interval {
    {
        let mut inner = tokio::time::interval_at(start, period);
        inner.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
        Interval { inner }
    }
}


thread_local! {
    static UI_THREAD: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

/// Marks the calling thread as the one that draws the UI, so that
/// [`assert_off_ui_thread`] catches blocking work there in debug builds.
/// Call it once, from the app's main thread.
pub fn mark_ui_thread() {
    UI_THREAD.with(|ui| ui.set(true));
}

/// Fails a debug build when `what` (fetching or reading image bytes, say)
/// runs on the thread [`mark_ui_thread`] marked. Image bytes are
/// fetched and read from the media cache on sync's threads, and GPUI
/// decodes them on its background executor. On the web everything shares
/// the page's one thread, so there is nothing to check.
#[track_caller]
pub fn assert_off_ui_thread(what: &str) {
    debug_assert!(
        !UI_THREAD.with(std::cell::Cell::get),
        "{what} ran on the UI thread"
    );
}

#[cfg(test)]
mod ui_thread_tests {
    #[test]
    fn other_threads_pass_the_check() {
        super::assert_off_ui_thread("a fetch");
        std::thread::spawn(|| {
            super::mark_ui_thread();
            let caught = std::panic::catch_unwind(|| super::assert_off_ui_thread("a fetch"));
            assert_eq!(caught.is_err(), cfg!(debug_assertions));
        })
        .join()
        .unwrap();
        // Marking one thread leaves the others alone.
        super::assert_off_ui_thread("a fetch");
    }
}
