import { hash, verify } from "@node-rs/argon2";

/**
 * Argon2id, per identity-tenancy-domain-model.md §3's "Authentication
 * design notes": "passwords must be hashed with Argon2id. Plaintext
 * password storage is never acceptable, in any environment." Defaults
 * from @node-rs/argon2 already select the argon2id variant with
 * reasonable cost parameters; not overridden here.
 */
export async function hashPassword(plaintext: string): Promise<string> {
  return hash(plaintext);
}

export async function verifyPassword(passwordHash: string, plaintext: string): Promise<boolean> {
  return verify(passwordHash, plaintext);
}
