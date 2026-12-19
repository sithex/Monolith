//! Count cumulative allocation requests on the measuring thread only.
use std::alloc::{GlobalAlloc, Layout, System};
use std::cell::Cell;

struct Meter;
thread_local! {
    static BYTES: Cell<Option<usize>> = const { Cell::new(None) };
}
#[global_allocator]
static METER: Meter = Meter;

fn account(size: usize) {
    BYTES.with(|bytes| {
        if let Some(n) = bytes.get() {
            bytes.set(Some(n.saturating_add(size)));
        }
    });
}

// SAFETY: the counter has no destructor and makes no allocations.
// Forward all requests to System with the original arguments.
unsafe impl GlobalAlloc for Meter {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        account(layout.size());
        unsafe { System.alloc(layout) }
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        account(layout.size());
        unsafe { System.alloc_zeroed(layout) }
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, size: usize) -> *mut u8 {
        account(size);
        unsafe { System.realloc(ptr, layout, size) }
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) }
    }
}

pub fn measure<T>(f: impl FnOnce() -> T) -> (T, usize) {
    BYTES.set(Some(0));
    let value = f();
    (value, BYTES.replace(None).unwrap_or_default())
}
