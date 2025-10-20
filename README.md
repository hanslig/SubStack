# SubStack

A subscription invoice management protocol built on the Stacks blockchain with auto-renewal, proration calculations, and usage-based billing capabilities.

## Overview

SubStack enables merchants to create flexible subscription plans and manage customer subscriptions with automated billing, usage tracking, and proration calculations. The protocol supports both fixed-rate and usage-based billing models, providing a comprehensive solution for recurring payment management on the Stacks blockchain.

## Features

- **Flexible Subscription Plans**: Create subscription plans with customizable billing periods (daily, weekly, monthly, yearly)
- **Usage-Based Billing**: Track and bill customers based on actual usage with configurable rates and limits
- **Auto-Renewal**: Automated subscription renewals with configurable settings
- **Proration Calculations**: Accurate proration for mid-cycle cancellations and plan changes
- **Invoice Management**: Comprehensive invoice generation and payment tracking
- **Multi-Merchant Support**: Multiple merchants can create and manage their own subscription plans
- **Customer Protection**: Usage limits and transparent billing with detailed invoice breakdowns

## Technical Specifications

**Blockchain**: Stacks
**Language**: Clarity (version 3)
**Contract Name**: SubStack
**Version**: 1.0.0

### Billing Periods

The contract supports four standard billing periods based on Stacks block times (approximately 10 minutes per block):

- **Daily**: 144 blocks (~24 hours)
- **Weekly**: 1,008 blocks (~7 days)
- **Monthly**: 4,320 blocks (~30 days)
- **Yearly**: 51,840 blocks (~360 days)

### Data Structures

**Subscription Plans**
- Plan ID, merchant address, plan name
- Base price and billing period
- Usage rate and maximum usage limits
- Active status and creation timestamp

**Subscriptions**
- Customer address and plan reference
- Status (active, cancelled, expired, suspended)
- Start block and next billing block
- Auto-renewal settings and prorated credits
- Total usage tracking

**Invoices**
- Subscription reference and parties involved
- Base amount, usage amount, and prorated amount
- Payment status and timestamps
- Usage units billed

**Usage Records**
- Per-subscription, per-billing-period tracking
- Usage units and last update timestamp

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) installed
- Node.js (v14 or higher)
- Git

### Setup

1. Clone the repository:
```bash
git clone <repository-url>
cd SubStack
```

2. Navigate to the contract directory:
```bash
cd SubStack_contract
```

3. Install dependencies:
```bash
npm install
```

4. Run tests (if available):
```bash
clarinet test
```

5. Check the contract:
```bash
clarinet check
```

## Usage Examples

### Creating a Subscription Plan

Merchants can create subscription plans with custom pricing and billing periods:

```clarity
;; Create a monthly plan at 1000 microSTX with usage-based billing
(contract-call? .SubStack create-plan
    "Premium Plan"
    u1000000           ;; base price in microSTX
    u4320              ;; monthly billing (blocks-per-month)
    u100               ;; 100 microSTX per usage unit
    u1000              ;; max 1000 usage units per period
)
;; Returns: (ok u1) - plan ID
```

### Subscribing to a Plan

Customers can subscribe to active plans:

```clarity
;; Subscribe to plan ID 1
(contract-call? .SubStack subscribe u1)
;; Returns: (ok u1) - subscription ID
```

### Recording Usage

Merchants record customer usage for usage-based billing:

```clarity
;; Record 50 usage units for subscription ID 1
(contract-call? .SubStack record-usage u1 u50)
;; Returns: (ok u50) - total usage for current billing period
```

### Paying an Invoice

Customers pay pending invoices:

```clarity
;; Pay invoice ID 1
(contract-call? .SubStack pay-invoice u1)
;; Returns: (ok true)
;; Transfers STX from customer to merchant
```

### Processing Renewal

Process auto-renewal when the billing period ends:

```clarity
;; Process renewal for subscription ID 1
(contract-call? .SubStack process-renewal u1)
;; Returns: (ok true)
;; Creates new invoice for next billing period
```

### Cancelling a Subscription

Customers can cancel with automatic proration:

```clarity
;; Cancel subscription ID 1
(contract-call? .SubStack cancel-subscription u1)
;; Returns: (ok u500000) - prorated credit amount
```

### Toggling Auto-Renewal

Customers can enable/disable auto-renewal:

```clarity
;; Toggle auto-renewal for subscription ID 1
(contract-call? .SubStack toggle-auto-renew u1)
;; Returns: (ok true/false) - new auto-renew status
```

### Reading Plan Information

```clarity
;; Get plan details
(contract-call? .SubStack get-plan u1)

;; Get subscription details
(contract-call? .SubStack get-subscription u1)

;; Get customer's subscription for a specific plan
(contract-call? .SubStack get-customer-subscription <customer-principal> u1)

;; Get invoice details
(contract-call? .SubStack get-invoice u1)

;; Get current usage
(contract-call? .SubStack get-current-usage u1)

;; Check if subscription needs renewal
(contract-call? .SubStack needs-renewal u1)

;; Calculate proration amount
(contract-call? .SubStack calculate-proration-amount u1 u2000)
```

## Contract Functions Documentation

### Public Functions

#### `create-plan`
Creates a new subscription plan (merchant only).

**Parameters:**
- `name` (string-ascii 50): Plan name
- `base-price` (uint): Base price in microSTX (must be > 0)
- `billing-period` (uint): Billing period in blocks (must be valid period constant)
- `usage-rate` (uint): Price per usage unit (0 for non-usage-based plans)
- `max-usage` (uint): Maximum usage units allowed (0 for unlimited)

**Returns:** `(ok plan-id)` or error

**Errors:**
- `err-invalid-amount`: Base price is 0
- `err-invalid-period`: Invalid billing period

---

#### `subscribe`
Subscribe a customer to an existing plan.

**Parameters:**
- `plan-id` (uint): ID of the plan to subscribe to

**Returns:** `(ok subscription-id)` or error

**Errors:**
- `err-not-found`: Plan doesn't exist or is inactive
- `err-already-exists`: Customer already subscribed to this plan

**Side Effects:**
- Creates subscription record
- Creates customer-subscription mapping
- Generates initial invoice

---

#### `pay-invoice`
Pay a pending invoice.

**Parameters:**
- `invoice-id` (uint): ID of the invoice to pay

**Returns:** `(ok true)` or error

**Errors:**
- `err-not-found`: Invoice doesn't exist
- `err-unauthorized`: Caller is not the customer
- `err-invalid-amount`: Invoice is not pending

**Side Effects:**
- Transfers STX from customer to merchant
- Updates invoice status to "paid"
- Records payment timestamp

---

#### `record-usage`
Record usage units for a subscription (merchant only).

**Parameters:**
- `subscription-id` (uint): ID of the subscription
- `usage-units` (uint): Number of usage units to record

**Returns:** `(ok total-usage-for-period)` or error

**Errors:**
- `err-not-found`: Subscription doesn't exist
- `err-unauthorized`: Caller is not the merchant
- `err-subscription-inactive`: Subscription is not active
- `err-invalid-usage`: Usage units is 0 or exceeds max limit

**Side Effects:**
- Updates usage record for current billing period
- Updates total usage on subscription

---

#### `process-renewal`
Process auto-renewal for a subscription.

**Parameters:**
- `subscription-id` (uint): ID of the subscription to renew

**Returns:** `(ok true)` or error

**Errors:**
- `err-not-found`: Subscription doesn't exist
- `err-subscription-inactive`: Subscription is not active or auto-renew is disabled
- `err-unauthorized`: Current block height is before next billing block

**Side Effects:**
- Creates renewal invoice (base price + usage charges)
- Updates next billing block
- Resets usage tracking for new period

---

#### `cancel-subscription`
Cancel a subscription with proration calculation.

**Parameters:**
- `subscription-id` (uint): ID of the subscription to cancel

**Returns:** `(ok prorated-credit)` or error

**Errors:**
- `err-not-found`: Subscription doesn't exist
- `err-unauthorized`: Caller is not the customer
- `err-subscription-inactive`: Subscription is not active

**Side Effects:**
- Updates subscription status to "cancelled"
- Disables auto-renewal
- Calculates and stores prorated credit

---

#### `toggle-auto-renew`
Enable or disable auto-renewal for a subscription.

**Parameters:**
- `subscription-id` (uint): ID of the subscription

**Returns:** `(ok new-status)` or error

**Errors:**
- `err-not-found`: Subscription doesn't exist
- `err-unauthorized`: Caller is not the customer
- `err-subscription-inactive`: Subscription is not active

**Side Effects:**
- Toggles auto-renew boolean

---

#### `deactivate-plan`
Deactivate a subscription plan (merchant only).

**Parameters:**
- `plan-id` (uint): ID of the plan to deactivate

**Returns:** `(ok true)` or error

**Errors:**
- `err-not-found`: Plan doesn't exist
- `err-unauthorized`: Caller is not the merchant

**Side Effects:**
- Sets plan's is-active to false
- Prevents new subscriptions (existing subscriptions continue)

---

### Read-Only Functions

#### `get-plan`
Retrieve plan details.

**Parameters:**
- `plan-id` (uint): ID of the plan

**Returns:** `(ok plan-data)` or `err-not-found`

---

#### `get-subscription`
Retrieve subscription details.

**Parameters:**
- `subscription-id` (uint): ID of the subscription

**Returns:** `(ok subscription-data)` or `err-not-found`

---

#### `get-customer-subscription`
Get a customer's subscription for a specific plan.

**Parameters:**
- `customer` (principal): Customer's address
- `plan-id` (uint): ID of the plan

**Returns:** `(ok subscription-mapping)` or `err-not-found`

---

#### `get-invoice`
Retrieve invoice details.

**Parameters:**
- `invoice-id` (uint): ID of the invoice

**Returns:** `(ok invoice-data)` or `err-not-found`

---

#### `get-current-usage`
Get usage data for the current billing period.

**Parameters:**
- `subscription-id` (uint): ID of the subscription

**Returns:** `(ok usage-data)` - returns default values if no usage recorded

---

#### `needs-renewal`
Check if a subscription needs renewal.

**Parameters:**
- `subscription-id` (uint): ID of the subscription

**Returns:** `(ok true/false)` or `err-not-found`

Returns true if:
- Subscription is active
- Auto-renew is enabled
- Current block height >= next billing block

---

#### `calculate-proration-amount`
Calculate prorated amount for a plan.

**Parameters:**
- `plan-id` (uint): ID of the plan
- `blocks-remaining` (uint): Number of blocks remaining in period

**Returns:** `(ok prorated-amount)` or `err-not-found`

---

## Deployment Guide

### Testnet Deployment

1. Configure your testnet settings in `settings/Testnet.toml`

2. Deploy using Clarinet:
```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

### Mainnet Deployment

1. Review and update mainnet configuration in `settings/Mainnet.toml`

2. Thoroughly test on testnet before mainnet deployment

3. Deploy to mainnet:
```bash
clarinet deployments generate --mainnet
clarinet deployments apply --mainnet
```

### Post-Deployment Verification

1. Verify contract deployment:
```bash
clarinet deployments check --mainnet
```

2. Test basic operations:
   - Create a test plan
   - Subscribe to the plan
   - Record usage
   - Process payment

3. Monitor contract interactions using a Stacks explorer

## Security Notes

### Access Control

- **Merchant Operations**: Only plan creators can record usage and deactivate their plans
- **Customer Operations**: Only subscription owners can cancel, toggle auto-renew, and pay invoices
- **Payment Security**: STX transfers are atomic and validated before state changes

### Important Considerations

1. **Proration Accuracy**: Proration calculations use integer division, which may result in minor rounding. The contract favors customers in edge cases.

2. **Usage Limits**: Merchants should set appropriate `max-usage` values to prevent excessive consumption. The contract enforces these limits strictly.

3. **Block Time Variance**: Billing periods are based on block counts. Actual time may vary slightly due to Stacks block time fluctuations.

4. **Auto-Renewal**: Subscriptions with auto-renewal enabled will generate invoices automatically. Customers should maintain sufficient STX balance or disable auto-renewal.

5. **Invoice Payment**: Invoices must be paid separately after creation. Failed payments do not automatically cancel subscriptions.

6. **Status Management**: Once a subscription is cancelled, it cannot be reactivated. Customers must create a new subscription.

7. **Plan Deactivation**: Deactivating a plan prevents new subscriptions but does not affect existing subscriptions.

### Best Practices

- **For Merchants**:
  - Set reasonable usage limits to prevent abuse
  - Monitor subscription renewals and usage patterns
  - Communicate billing terms clearly to customers
  - Test plans thoroughly on testnet before mainnet deployment

- **For Customers**:
  - Review plan terms before subscribing
  - Monitor usage to avoid exceeding limits
  - Maintain sufficient STX balance for auto-renewals
  - Cancel subscriptions before the next billing period if desired

- **For Integrators**:
  - Implement proper error handling for all contract calls
  - Validate plan and subscription IDs before operations
  - Cache read-only data to reduce on-chain queries
  - Use the `needs-renewal` function to identify subscriptions requiring renewal
  - Build user-friendly interfaces for invoice management

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | err-owner-only | Operation restricted to contract owner |
| u101 | err-not-found | Requested resource not found |
| u102 | err-already-exists | Resource already exists |
| u103 | err-unauthorized | Caller not authorized for operation |
| u104 | err-invalid-amount | Invalid amount provided |
| u105 | err-invalid-period | Invalid billing period |
| u106 | err-subscription-inactive | Subscription is not active |
| u107 | err-subscription-active | Subscription is already active |
| u108 | err-insufficient-payment | Payment amount insufficient |
| u109 | err-invalid-usage | Invalid usage value |

## License

This project is provided as-is for educational and commercial use. Please review and test thoroughly before deploying to mainnet.

## Support

For issues, questions, or contributions, please open an issue in the repository or contact the development team.
