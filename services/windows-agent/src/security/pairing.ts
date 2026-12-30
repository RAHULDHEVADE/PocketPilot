import { randomUUID } from 'node:crypto';
import { generateDeviceToken, generatePairingCode, hashSecret } from './crypto';
import { AgentDatabase, DeviceRecord } from '../storage/database';

export interface PairingResult {
  device: DeviceRecord;
  token: string;
}

export class PairingService {
  constructor(
    private readonly database: AgentDatabase,
    private readonly lifetimeMs = 5 * 60 * 1000
  ) {}

  createCode(): { code: string; expiresAt: number } {
    const code = generatePairingCode();
    const expiresAt = Date.now() + this.lifetimeMs;
    this.database.createPairingCode(hashSecret(code), expiresAt);
    return { code, expiresAt };
  }

  pair(code: string, deviceName: string): PairingResult | null {
    const normalizedName = deviceName.trim();
    if (!normalizedName || normalizedName.length > 64 || code.length > 128) return null;
    if (!this.database.consumePairingCode(hashSecret(code))) return null;
    const token = generateDeviceToken();
    const device = this.database.addDevice(randomUUID(), normalizedName, hashSecret(token));
    this.database.addAuditEvent({ event: 'device.paired', deviceId: device.id });
    return { device, token };
  }

  authenticate(token: string): DeviceRecord | null {
    if (!token || token.length > 128) return null;
    return this.database.authenticateDevice(hashSecret(token));
  }

  listDevices(): DeviceRecord[] {
    return this.database.listDevices();
  }

  revoke(deviceId: string): boolean {
    const revoked = this.database.revokeDevice(deviceId);
    if (revoked) this.database.addAuditEvent({ event: 'device.revoked', deviceId });
    return revoked;
  }
}
