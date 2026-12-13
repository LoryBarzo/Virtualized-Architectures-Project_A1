import argparse
import random
import time
import requests


def generate_random_cdr() -> dict:
    service_type = random.choice(["VOICE", "SMS", "DATA"])
    # SUPI simulato con MCC-MNC (es. 20801 = Francia, 22210 = Italia)
    mcc_mnc = random.choice(["20801", "22210"])
    subscriber_id = f"{mcc_mnc}{random.randint(1000000000, 9999999999)}"

    if service_type == "VOICE":
        return {
            "subscriber_id": subscriber_id,
            "service_type": "VOICE",
            "slice_sst": 1,
            "duration_sec": random.randint(5, 900),
            "data_volume_mb": 0.0,
            "sms_status": None,
        }
    elif service_type == "SMS":
        return {
            "subscriber_id": subscriber_id,
            "service_type": "SMS",
            "slice_sst": 1,
            "duration_sec": 0,
            "data_volume_mb": 0.0,
            "sms_status": random.choices(["DELIVERED", "FAILED"], weights=[95, 5])[0],
        }
    else:  # DATA
        return {
            "subscriber_id": subscriber_id,
            "service_type": "DATA",
            "slice_sst": random.choice([1, 2]),  # 1 = eMBB, 2 = URLLC
            "duration_sec": 0,
            "data_volume_mb": round(random.uniform(0.5, 500.0), 2),
            "sms_status": None,
        }


def main():
    parser = argparse.ArgumentParser(description="Synthetic 5G CDR Traffic Generator")
    parser.add_argument("--url", default="http://localhost:8001", help="Target base URL")
    parser.add_argument("--count", type=int, default=50, help="Number of CDRs to send")
    parser.add_argument("--delay", type=float, default=0.02, help="Delay between requests (seconds)")
    args = parser.parse_args()

    success = 0
    failed = 0
    print(f"Sending {args.count} synthetic 5G CDRs to {args.url}/cdr ...")

    for i in range(1, args.count + 1):
        payload = generate_random_cdr()
        try:
            resp = requests.post(f"{args.url}/cdr", json=payload, timeout=5)
            if resp.status_code == 201:
                success += 1
            else:
                failed += 1
                print(f"[{i}] Error {resp.status_code}: {resp.text}")
        except requests.RequestException as exc:
            failed += 1
            print(f"[{i}] Request failed: {exc}")

        if args.delay > 0:
            time.sleep(args.delay)

    print(f"Done. Success: {success}, Failed: {failed}")


if __name__ == "__main__":
    main()
