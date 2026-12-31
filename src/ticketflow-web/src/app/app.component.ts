import { Component, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';

interface RuntimeConfig {
  environmentName: string;
  bannerText: string;
}

interface CatalogEvent {
  id: number;
  title: string;
  venue: string;
  ticketPrice: number;
}

@Component({
  selector: 'app-root',
  standalone: true,
  imports: [CommonModule, FormsModule],
  template: `
    <header>
      <h1>TicketFlow Delivery Platform</h1>
      <div>
        <span class="badge" data-testid="env-badge">ENV: {{ config.environmentName }}</span>
        <span class="badge" data-testid="slot-badge">SLOT: {{ slot }}</span>
        <span class="badge" data-testid="version-badge">VERSION: {{ version }}</span>
      </div>
      <div class="banner" *ngIf="flashDiscounts">
        Flash Discounts Active (15% OFF via Feature Toggle!)
      </div>
    </header>

    <section>
      <h2>Upcoming Events</h2>
      <div class="card" *ngFor="let ev of events" data-testid="event-card">
        <h3>{{ ev.title }}</h3>
        <p>Venue: {{ ev.venue }} — Price: {{ ev.ticketPrice | currency }}</p>
        <button (click)="bookTicket(ev)">Book 1 Ticket</button>
      </div>
      <p *ngIf="statusMessage" data-testid="order-status">{{ statusMessage }}</p>
    </section>
  `
})
export class AppComponent implements OnInit {
  config: RuntimeConfig = { environmentName: 'UNKNOWN', bannerText: '' };
  events: CatalogEvent[] = [];
  version = 'dev';
  slot = 'local';
  flashDiscounts = false;
  statusMessage = '';

  async ngOnInit(): Promise<void> {
    try {
      const cfgRes = await fetch('/assets/runtime/config.json', { cache: 'no-store' });
      if (cfgRes.ok) this.config = await cfgRes.json();
    } catch { /* fallback defaults */ }

    try {
      const [evRes, verRes, featRes] = await Promise.all([
        fetch('/api/catalog/events'),
        fetch('/api/ordering/version'),
        fetch('/api/features')
      ]);
      if (evRes.ok) this.events = await evRes.json();
      if (verRes.ok) {
        const v = await verRes.json();
        this.version = v.version ?? 'dev';
        this.slot = v.slot ?? 'local';
      }
      if (featRes.ok) {
        const f = await featRes.json();
        this.flashDiscounts = Boolean(f.flashDiscounts);
      }
    } catch {
      this.statusMessage = 'Unable to reach TicketFlow APIs.';
    }
  }

  async bookTicket(ev: CatalogEvent): Promise<void> {
    const res = await fetch('/api/orders', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        eventId: ev.id,
        eventTitle: ev.title,
        customerName: 'Web Customer',
        quantity: 1,
        unitPrice: ev.ticketPrice
      })
    });
    this.statusMessage = res.ok ? `Order created for ${ev.title}` : `Order failed (${res.status})`;
  }
}
