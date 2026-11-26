const csrfToken = document.querySelector('meta[name="csrf-token"]').getAttribute('content');
const liveSocket = new window.LiveView.LiveSocket('/live', window.Phoenix.Socket, {params: {_csrf_token: csrfToken}});

// A switched/logout session must not leave a disconnected adult view on screen.
async function verifyProfile() {
  const profile = document.querySelector('[data-profile-id]');
  if (!profile) return;
  try {
    const response = await fetch('/session', {credentials: 'same-origin', cache: 'no-store'});
    if (response.status === 401) {
      window.location.replace('/login');
    } else if (response.ok) {
      const current = await response.json();
      if (String(current.member_id) !== profile.dataset.profileId) window.location.replace('/');
    }
  } catch (_) {
    // An offline collector/dashboard can reconnect without changing identity.
  }
}
liveSocket.getSocket().onClose(verifyProfile);
window.addEventListener('focus', verifyProfile);
window.addEventListener('pageshow', verifyProfile);
liveSocket.connect();
window.liveSocket = liveSocket;
