#![allow(dead_code)]
extern crate self as idevice;
use std::sync::atomic::{AtomicUsize, Ordering::SeqCst};
static CONNECTIONS: AtomicUsize = AtomicUsize::new(0);
static REQUESTS: AtomicUsize = AtomicUsize::new(0);
static LISTINGS: AtomicUsize = AtomicUsize::new(0);
mod tcp {
    pub mod handle {
        pub struct AdapterHandle;
    }
}
struct RsdHandshake;
fn require_prepared_service(_: &RsdHandshake, _: &str) -> Result<(), ()> {
    Ok(())
}
trait RsdService {
    fn rsd_service_name() -> String;
}
mod core_device {
    use super::*;
    pub struct AppListEntry {
        pub name: String,
        pub bundle_identifier: String,
        pub is_hidden: bool,
        pub is_internal: bool,
        pub is_app_clip: bool,
    }

    fn app(name: &str, bundle: &str) -> AppListEntry {
        AppListEntry {
            name: name.into(),
            bundle_identifier: bundle.into(),
            is_hidden: false,
            is_internal: false,
            is_app_clip: false,
        }
    }
    pub struct AppServiceClient;
    impl RsdService for AppServiceClient {
        fn rsd_service_name() -> String {
            "appservice".into()
        }
    }
    impl AppServiceClient {
        pub async fn connect_rsd(
            _: &mut tcp::handle::AdapterHandle,
            _: &mut RsdHandshake,
        ) -> Result<Self, ()> {
            CONNECTIONS.fetch_add(1, SeqCst);
            Ok(Self)
        }
        pub async fn list_apps(
            &mut self, clips: bool, removable: bool, hidden: bool, internal: bool, defaults: bool,
        ) -> Result<Vec<AppListEntry>, ()> {
            assert!(!clips && removable && !hidden && !internal && defaults);
            let iteration = LISTINGS.fetch_add(1, SeqCst);
            tokio::time::sleep(std::time::Duration::from_millis(50)).await;
            let mut apps = vec![
                app("Messages", "test.messages"),
                app("Music", "test.first"),
                app("Music", "test.second"),
                AppListEntry { is_hidden: true, ..app("Hidden", "test.hidden") },
                AppListEntry { is_internal: true, ..app("Internal", "test.internal") },
                AppListEntry { is_app_clip: true, ..app("Clip", "test.clip") },
            ];
            if iteration > 0 {
                apps.push(app("New-App+", "test.new"));
            }
            Ok(apps)
        }
        pub async fn launch_application(
            &mut self,
            target: &str,
            args: &[&str],
            kill: bool,
            suspended: bool,
            _: Option<()>,
            _: Option<()>,
            _: Option<()>,
        ) -> Result<(), ()> {
            assert!(args.is_empty() && !kill && !suspended);
            assert!(matches!(target, "com.apple.mobiletimer" | "com.spotify.client" | "com.apple.Maps" |
                "com.burbn.instagram" | "test.messages" | "test.new"));
            REQUESTS.fetch_add(1, SeqCst);
            if target == "com.apple.Maps" {
                std::future::pending().await
            } else {
                Ok(())
            }
        }
    }
}
include!("quick-launch.rs");

#[tokio::test(start_paused = true)]
async fn launch_installed_by_display_name() {
    use quick_launch::*;
    fn begin(name: &str) -> u64 {
        let name = std::ffi::CString::new(name).unwrap();
        unsafe { skydive_launch_named(name.as_ptr()) }
    }
    REQUESTS.store(0, SeqCst);
    LISTINGS.store(0, SeqCst);
    let worker = tokio::spawn(serve(tcp::handle::AdapterHandle, RsdHandshake));
    tokio::task::yield_now().await;
    assert_eq!(begin(" "), 0);
    for (name, outcome) in [
        ("New App Plus", -5), ("New App Plus", 1), ("Messages", 1), ("MESSAGES", 1),
        ("Music", -5), ("Hidden", -5), ("Internal", -5), ("Clip", -5),
        ("test.messages", -5), ("Mess", -5), ("Not installed", -5),
    ] {
        let id = begin(name);
        assert_ne!(id, 0);
        tokio::task::yield_now().await;
        tokio::time::advance(std::time::Duration::from_millis(60)).await;
        tokio::task::yield_now().await;
        assert_eq!(skydive_launch_poll(id, true), outcome);
    }
    let cancelled = begin("Messages");
    tokio::task::yield_now().await;
    assert_eq!(skydive_launch_poll(cancelled, true), 0);
    tokio::time::advance(std::time::Duration::from_millis(60)).await;
    tokio::task::yield_now().await;
    assert_eq!(REQUESTS.load(SeqCst), 3);
    worker.abort();
    let _ = worker.await;
}

#[tokio::test(start_paused = true)]
async fn connection_reuse_and_timeout() {
    use quick_launch::*;
    REQUESTS.store(0, SeqCst);
    CONNECTIONS.store(0, SeqCst);
    LISTINGS.store(0, SeqCst);
    let worker = tokio::spawn(serve(tcp::handle::AdapterHandle, RsdHandshake));
    tokio::task::yield_now().await;
    for target in [1, 2, 4, 3, 1] {
        let id = skydive_launch_begin(target);
        assert_ne!(id, 0);
        tokio::task::yield_now().await;
        if target == 3 {
            assert_eq!(CONNECTIONS.load(SeqCst), 1);
            tokio::time::advance(std::time::Duration::from_secs(3)).await;
            tokio::task::yield_now().await;
        }
        assert_eq!(
            skydive_launch_poll(id, true),
            if target == 3 { -4 } else { 1 }
        );
    }
    assert_eq!(REQUESTS.load(SeqCst), 5);
    assert_eq!(LISTINGS.load(SeqCst), 0);
    assert_eq!(CONNECTIONS.load(SeqCst), 2);
    worker.abort();
    let _ = worker.await;
    assert!(!skydive_launch_available());
}
