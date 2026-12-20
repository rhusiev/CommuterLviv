import { useEffect, useState, type FormEvent } from "react";
import { api, ApiError } from "../lib/api";
import { t } from "../lib/i18n";

/** Sign in, register, or take up an invite. Which of the three the server allows
 * is its `COMMUTERLVIV_REGISTRATION`, read from `/api/health`. */
export function SignIn({
  code,
  onIn,
  onBack,
  note,
}: {
  code: string | null;
  onIn: () => void;
  onBack?: () => void;
  /** Word carried over the sign-out into this screen */
  note?: string | null;
}) {
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [remember, setRemember] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [signingUp, setSigningUp] = useState(false);
  // Until the server answers, offer the way in that every deployment accepts
  const [mode, setMode] = useState("code");
  // Whether a guest may go on without signing in, from the same answer
  const [needAccount, setNeedAccount] = useState(true);

  useEffect(() => {
    api.health().then((h) => {
      setMode(h.registration ?? "code");
      setNeedAccount(h.accounts ?? true);
    }, () => {});
  }, []);

  const joining = code !== null || signingUp;

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!username.trim() || !password) {
      setError(t.fillBoth);
      return;
    }
    setBusy(true);
    setError("");
    try {
      if (joining) await api.register(code ?? "", username, password, remember);
      else await api.login(username, password, remember);
      history.replaceState(null, "", "/");
      onIn();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : t.wrong);
      setBusy(false);
    }
  };

  return (
    <div className="flex min-h-dvh items-center justify-center bg-plate p-6">
      <form onSubmit={submit} noValidate className="panel w-full max-w-sm space-y-4 p-6">
        <div>
          <h1 className="text-xl font-semibold text-slate-100">{t.appName}</h1>
          <p className="mt-1 text-sm text-slate-400">
            {!joining
              ? needAccount
                ? t.signInHint
                : t.signInHintGuest
              : code !== null
                ? t.inviteHint
                : t.registerHint}
          </p>
        </div>

        <label className="block">
          <span className="text-xs uppercase tracking-wide text-slate-400">{t.username}</span>
          <input
            value={username}
            onChange={(e) => setUsername(e.target.value)}
            // Older password managers key off the name, newer off autoComplete
            name="username"
            autoComplete="username"
            autoFocus
            required
            className="field mt-1"
          />
        </label>

        <label className="block">
          <span className="text-xs uppercase tracking-wide text-slate-400">{t.password}</span>
          <input
            type="password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            name="password"
            autoComplete={joining ? "new-password" : "current-password"}
            required
            className="field mt-1"
          />
          {joining && <span className="mt-1 block text-xs text-slate-400">{t.passwordHint}</span>}
        </label>

        <label className="flex items-center gap-2 text-sm text-slate-300">
          <input
            type="checkbox"
            checked={remember}
            onChange={(e) => setRemember(e.target.checked)}
            className="size-4 accent-accent"
          />
          {t.stayIn}
        </label>

        {note && <p className="text-center text-sm text-slate-300">{note}</p>}
        {error && <p className="text-sm text-rose-400">{error}</p>}

        <button
          type="submit"
          disabled={busy}
          className="btn w-full py-2 disabled:opacity-50"
        >
          {joining ? t.createAccount : t.signIn}
        </button>

        {(joining || mode === "open") && (
          <button
            type="button"
            onClick={() => {
              // An error belonged to the other form: leave it behind there
              setError("");
              if (!joining) {
                setSigningUp(true);
                return;
              }
              setSigningUp(false);
              // An invite is in the address bar, so dropping it takes a reload
              if (code !== null) {
                history.replaceState(null, "", "/");
                location.reload();
              }
            }}
            className="w-full text-sm text-slate-400 hover:text-slate-300"
          >
            {joining ? t.haveAccount : t.wantAccount}
          </button>
        )}

        {onBack && (
          <button
            type="button"
            onClick={onBack}
            className="w-full text-sm text-slate-400 hover:text-slate-200"
          >
            {t.backToMap}
          </button>
        )}
      </form>
    </div>
  );
}
