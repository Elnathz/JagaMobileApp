use std::{
    collections::HashMap,
    sync::Mutex,
    time::{Duration, Instant},
};

use crate::error::AppError;

const WINDOW: Duration = Duration::from_secs(15 * 60);
const MAX_ACCOUNT_FAILURES: usize = 5;
const MAX_IP_ATTEMPTS: usize = 30;

#[derive(Debug, Default)]
pub struct LoginRateLimiter {
    account_failures: Mutex<HashMap<String, Vec<Instant>>>,
    ip_attempts: Mutex<HashMap<String, Vec<Instant>>>,
}

impl LoginRateLimiter {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn check_and_record_ip(&self, ip: &str) -> Result<(), AppError> {
        let now = Instant::now();
        let mut guard = self
            .ip_attempts
            .lock()
            .map_err(|_| AppError::InternalMsg("rate limiter lock poisoned".to_string()))?;
        let entries = guard.entry(ip.to_string()).or_default();
        entries.retain(|t| now.duration_since(*t) < WINDOW);
        if entries.len() >= MAX_IP_ATTEMPTS {
            let oldest = entries[0];
            let rem = WINDOW.saturating_sub(now.duration_since(oldest)).as_secs();
            return Err(AppError::RateLimited {
                retry_after_secs: rem.max(1),
            });
        }
        entries.push(now);
        Ok(())
    }

    pub fn check_account(&self, username_norm: &str) -> Result<(), AppError> {
        let now = Instant::now();
        let mut guard = self
            .account_failures
            .lock()
            .map_err(|_| AppError::InternalMsg("rate limiter lock poisoned".to_string()))?;
        if let Some(entries) = guard.get_mut(username_norm) {
            entries.retain(|t| now.duration_since(*t) < WINDOW);
            if entries.len() >= MAX_ACCOUNT_FAILURES {
                let oldest = entries[0];
                let rem = WINDOW.saturating_sub(now.duration_since(oldest)).as_secs();
                return Err(AppError::RateLimited {
                    retry_after_secs: rem.max(1),
                });
            }
        }
        Ok(())
    }

    pub fn record_account_failure(&self, username_norm: &str) {
        let now = Instant::now();
        if let Ok(mut guard) = self.account_failures.lock() {
            let entries = guard.entry(username_norm.to_string()).or_default();
            entries.retain(|t| now.duration_since(*t) < WINDOW);
            entries.push(now);
        }
    }

    pub fn clear_account_failures(&self, username_norm: &str) {
        if let Ok(mut guard) = self.account_failures.lock() {
            guard.remove(username_norm);
        }
    }
}
