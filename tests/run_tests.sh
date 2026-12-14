#!/usr/bin/env bash
# ======================================================================
#  Automated end-to-end tests for the ORS server.
#
#  Talks to a RUNNING ors_server over TCP (bash /dev/tcp) and checks the
#  replies: protocol, login and lockout, roles, products, cart, every
#  payment path, checkout rollback, order lifecycle, cancellation and
#  restock, reports, SQL-injection handling and (optionally) concurrency.
#
#  Usage:  ./tests/run_tests.sh [-H host] [-p port] [-a admin] [-w password] [-L]
#     -L   skip the concurrency (load) test
#  Or:     make test
#
#  The tests ADD data (test customers, a test product, a few orders).
#  Reset the database afterwards for a clean demo (see INSTALLATION.md).
#  Exit code: 0 if every test passed, 1 otherwise.
# ======================================================================
set -u

HOST=127.0.0.1 PORT=8080 ADMIN=admin ADMIN_PW='Admin@123' LOAD=1
while getopts "H:p:a:w:L" o; do
    case $o in
        H) HOST=$OPTARG ;; p) PORT=$OPTARG ;; a) ADMIN=$OPTARG ;;
        w) ADMIN_PW=$OPTARG ;; L) LOAD=0 ;;
        *) echo "usage: $0 [-H host] [-p port] [-a admin] [-w password] [-L]"; exit 2 ;;
    esac
done
# host and port go into a /dev/tcp path: accept only plain names/addresses and numbers
if ! [[ $HOST =~ ^[A-Za-z0-9._:-]+$ && $PORT =~ ^[0-9]{1,5}$ ]]; then
    echo "Invalid host or port: '$HOST' '$PORT'"; exit 2
fi
cd "$(dirname "$0")/.." || exit 2

PASS=0 FAIL=0
SUF=$(( $(date +%s) % 1000000 ))$RANDOM        # makes names unique per run
if [ -t 1 ]; then G=$'\e[32m' R=$'\e[31m' B=$'\e[1m' N=$'\e[0m'; else G= R= B= N=; fi

section() { printf '\n%s== %s ==%s\n' "$B" "$1" "$N"; }
ok()   { PASS=$((PASS + 1)); printf '  %sPASS%s  %s\n' "$G" "$N" "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf '  %sFAIL%s  %s\n        got: %s\n' "$R" "$N" "$1" "$2"; }

# ---------------------------------------------------------------------
#  Connections: each one is a file descriptor. STATUS = first reply line,
#  BODY = the following lines (until the "." line).
# ---------------------------------------------------------------------
open_conn() {          # open_conn FD
    local opened=1
    case $1 in          # fixed descriptor numbers (no dynamic code)
        3) { exec 3<>"/dev/tcp/$HOST/$PORT"; } 2>/dev/null || opened=0 ;;
        4) { exec 4<>"/dev/tcp/$HOST/$PORT"; } 2>/dev/null || opened=0 ;;
        5) { exec 5<>"/dev/tcp/$HOST/$PORT"; } 2>/dev/null || opened=0 ;;
        *) echo "open_conn: unsupported descriptor $1"; exit 2 ;;
    esac
    if [ $opened = 0 ]; then
        echo "${R}Cannot connect to ors_server at $HOST:$PORT. Start it first: ./bin/ors_server${N}"
        exit 1
    fi
    read_reply "$1"    # greeting
}
read_reply() {         # read_reply FD
    STATUS= BODY=
    local line first=1
    while IFS= read -r -t 15 line <&"$1"; do
        [ "$line" = "." ] && return 0
        if [ $first = 1 ]; then STATUS=$line; first=0; else BODY+="${line#.}"$'\n'; fi
    done
    STATUS="(no reply / timeout)"
    return 1
}
send() {               # send FD COMMAND
    printf '%s\n' "$2" >&"$1"
    read_reply "$1"
}

# expect FD ok|err "command" "description" ["text that must appear in the reply"]
expect() {
    local fd=$1 want=$2 cmd=$3 what=$4 needle=${5:-}
    send "$fd" "$cmd"
    local got=ERR
    [[ $STATUS == OK* ]] && got=OK
    if [[ $got != "${want^^}" ]]; then bad "$what" "$STATUS"; return 1; fi
    if [[ -n $needle && "$STATUS"$'\n'"$BODY" != *"$needle"* ]]; then bad "$what" "$STATUS (missing '$needle')"; return 1; fi
    ok "$what"
}
stock_of() {           # stock_of FD PRODUCT_ID -> echoes the stock column
    send "$1" "VIEW_PRODUCT|$2"
    printf '%s' "$BODY" | sed -n 2p | cut -d'|' -f5
}
check_eq() {           # check_eq ACTUAL EXPECTED "description"
    if [ "$1" = "$2" ]; then ok "$3"; else bad "$3" "'$1' (expected '$2')"; fi
}

C=3 A=4 D=5            # customer, admin and spare connections
CUST="tc$SUF" LOCK="lk$SUF" PW='Test@1234'

# ======================================================================
section "Protocol"
open_conn $C
expect $C ok  "PING" "PING answers PONG" "PONG"
expect $C err "NO_SUCH_COMMAND" "Unknown command is rejected"
expect $C err "CART_VIEW" "Customer commands need a login" "log in"
expect $C ok  "HELP" "HELP lists the commands" "LIST_PRODUCTS"
expect $C ok  "LIST_PRODUCTS" "Catalogue can be browsed without logging in" "product(s)"

# ======================================================================
section "Accounts and login"
expect $C err "REGISTER|$CUST|short|Test Customer|$CUST@example.com" "Weak password is refused"
expect $C err "REGISTER|a!|$PW|Test Customer|$CUST@example.com" "Invalid username is refused"
expect $C ok  "REGISTER|$CUST|$PW|Test Customer|$CUST@example.com||1 Test Street, Test City" "New customer can register"
expect $C err "REGISTER|$CUST|$PW|Test Customer|$CUST@example.com" "Duplicate username is refused"
expect $C err "LOGIN|$CUST|Wrong@1234" "Wrong password is refused"
expect $C ok  "LOGIN|$CUST|$PW" "Correct password logs in" "Welcome"
expect $C ok  "PROFILE" "Profile shows the customer" "$CUST"
expect $C err "ADD_PRODUCT|Hack|Test|1|1|1" "Customer cannot run admin commands" "administrators only"

open_conn $D
expect $D ok "REGISTER|$LOCK|$PW|Lock Test|$LOCK@example.com" "Second test customer registers"
for i in 1 2 3 4 5; do send $D "LOGIN|$LOCK|Wrong@1234"; done
expect $D err "LOGIN|$LOCK|$PW" "After 5 wrong passwords the account is locked" "locked"
send $D "QUIT"; exec 5>&-

# ======================================================================
section "Admin: products and stock"
open_conn $A
expect $A ok "LOGIN|$ADMIN|$ADMIN_PW" "Admin logs in"
PNAME="Test Product $SUF"
if expect $A ok "ADD_PRODUCT|$PNAME|Testing|100.00|5|2|Created by run_tests.sh" "Admin adds a product"; then
    PID=$(sed -n 's/.*Product #\([0-9]*\).*/\1/p' <<<"$STATUS")
else
    echo "${R}Cannot continue without a test product.${N}"; exit 1
fi
expect $A err "ADD_PRODUCT|$PNAME|Testing|100.00|5|2" "Duplicate product name is refused"
expect $A err "ADD_PRODUCT|Bad Price $SUF|Testing|-5|5|2" "Negative price is refused"
expect $A err "ADD_PRODUCT|Bad Price $SUF|Testing|100000000|5|2" "Price above the database column limit is refused"
expect $A ok  "UPDATE_PRODUCT|$PID|price|150.00" "Admin changes the price"
expect $A ok  "RESTOCK|$PID|5|test restock" "Admin restocks" "from 5 to 10"
expect $A ok  "ADJUST_STOCK|$PID|5|back to 5" "Admin sets stock directly" "to 5"
check_eq "$(stock_of $A "$PID")" 5 "Stock is 5"

# ======================================================================
section "Cart and payments"
expect $C err "CART_ADD|$PID|500" "Cannot add more than the stock"
expect $C ok  "CART_ADD|$PID|2" "Add 2 to the cart"
expect $C ok  "CART_VIEW" "Cart shows the item" "Rs 300.00"
expect $C err "CHECKOUT|CARD|4000000000020000|12/30|123" "Card ending in 0000 is declined" "declined"
check_eq "$(stock_of $A "$PID")" 5 "Declined payment rolled back: stock still 5"
expect $C ok  "CART_VIEW" "Declined payment rolled back: cart kept" "1 item"
expect $C err "CHECKOUT|CARD|4111111111111112|12/30|123" "Card failing the Luhn check is refused"
expect $C err "CHECKOUT|CARD|4111111111111111|01/20|123" "Expired card is refused"
expect $C err "CHECKOUT|UPI|fail@bank" "UPI id starting with 'fail' is declined" "declined"
expect $C ok  "CHECKOUT|CARD|4111111111111111|12/30|123" "Valid card is approved" "placed"
O1=$(sed -n 's/.*Order #\([0-9]*\).*/\1/p' <<<"$STATUS")
check_eq "$(stock_of $A "$PID")" 3 "Stock dropped from 5 to 3"

send $C "CART_ADD|$PID|1"
expect $C ok "CHECKOUT|COD" "Cash on delivery order is placed" "Cash on delivery"
O2=$(sed -n 's/.*Order #\([0-9]*\).*/\1/p' <<<"$STATUS")
send $C "CART_ADD|$PID|1"
expect $C ok "CHECKOUT|UPI|tester@bank" "UPI payment is approved" "placed"
O3=$(sed -n 's/.*Order #\([0-9]*\).*/\1/p' <<<"$STATUS")
check_eq "$(stock_of $A "$PID")" 1 "Stock is now 1"
expect $C ok "MY_ORDERS" "My orders lists the COD order as PENDING" "PENDING"

# ======================================================================
section "Orders: tracking, cancel, lifecycle"
expect $C ok  "ORDER_DETAILS|$O1" "Customer can track an order" "PLACED"
expect $C ok  "CANCEL_ORDER|$O3" "Customer cancels the UPI order" "refund"
check_eq "$(stock_of $A "$PID")" 2 "Cancelling put the stock back (1 -> 2)"
expect $A err "UPDATE_ORDER_STATUS|$O1|DELIVERED" "Cannot jump from PLACED to DELIVERED"
expect $A ok  "UPDATE_ORDER_STATUS|$O2|CONFIRMED" "PLACED -> CONFIRMED"
expect $A ok  "UPDATE_ORDER_STATUS|$O2|SHIPPED" "CONFIRMED -> SHIPPED"
expect $A err "CANCEL_ORDER|$O2" "Admin account cannot use the customer cancel command"
expect $C err "CANCEL_ORDER|$O2" "Customer cannot cancel a shipped order"
expect $A ok  "UPDATE_ORDER_STATUS|$O2|DELIVERED" "COD order delivered: cash marked as paid" "marked PAID"
expect $A err "UPDATE_ORDER_STATUS|$O2|CANCELLED" "A delivered order cannot be cancelled"
expect $C ok  "ORDER_DETAILS|$O2" "Tracking shows the full history" "SHIPPED"

# ======================================================================
section "Out of stock"
expect $A ok  "ADJUST_STOCK|$PID|0|sold out" "Admin sets stock to 0"
expect $C ok  "CART_CLEAR" "Customer empties the cart"
expect $C err "CART_ADD|$PID|1" "Out-of-stock product cannot be added" "out of stock"

# ======================================================================
section "Reports"
expect $A ok "REPORT_SUMMARY" "Business summary" "Revenue collected"
expect $A ok "REPORT_SALES|7" "Daily sales report" "Sales for the last 7 day(s)"
expect $A ok "REPORT_TOP|5" "Top products report"
expect $A ok "REPORT_CATEGORY" "Sales by category report" "Testing"
expect $A ok "REPORT_INVENTORY" "Inventory report" "$PNAME"
expect $A ok "REPORT_STOCK_LOG|$PID" "Stock log records sales and the cancel" "CANCEL"
expect $A ok "SERVER_STATS" "Server statistics" "Uptime"

# ======================================================================
section "Security"
expect $C ok "LIST_PRODUCTS|' OR '1'='1" "SQL injection in search finds nothing" "0 product(s)"
expect $C ok "LIST_PRODUCTS|zz_zz" "'_' is searched literally, not as a LIKE wildcard" "0 product(s)"
expect $C ok "LIST_PRODUCTS|zz%zz" "'%' is searched literally, not as a LIKE wildcard" "0 product(s)"
expect $C ok "UPDATE_PROFILE|full_name|O'Brien\"; DROP TABLE users; --" "Quotes in input are stored safely"
expect $C ok "PROFILE" "...and read back unchanged" "O'Brien\"; DROP TABLE users; --"

# ======================================================================
section "Two sessions of one customer"
expect $A ok  "ADJUST_STOCK|$PID|300|cart limit test" "Admin sets stock to 300"
send $C "CART_CLEAR"
open_conn $D
expect $D ok  "LOGIN|$CUST|$PW" "Same customer logs in a second time"
# both sessions ask for 100 units at the same moment; the limit is 100 per product
printf 'CART_ADD|%s|100\n' "$PID" >&$C
printf 'CART_ADD|%s|100\n' "$PID" >&$D
read_reply $C; R1=$STATUS
read_reply $D; R2=$STATUS
check_eq "$(printf '%s\n%s\n' "$R1" "$R2" | grep -c '^OK')" 1 "Simultaneous adds: only one fits the 100-unit limit"
expect $C ok  "CART_VIEW" "Cart holds exactly 100" "|100|"
send $C "CART_CLEAR"

send $A "LIST_CUSTOMERS|$CUST"
CID=$(grep "|$CUST|" <<<"$BODY" | cut -d'|' -f1)
expect $A ok  "SET_USER_ACTIVE|$CID|0" "Admin disables the customer while logged in"
expect $D err "CART_VIEW" "Open session is ended at its next command" "disabled"
expect $D err "CART_VIEW" "...and stays logged out" "log in"
expect $C err "CHECKOUT|COD" "The other open session cannot check out either" "disabled"
expect $A ok  "SET_USER_ACTIVE|$CID|1" "Admin enables the customer again"
expect $C ok  "LOGIN|$CUST|$PW" "Customer can log in again"
expect $A ok  "LIST_CUSTOMERS|$CUST" "Customer list shows money actually paid" "Paid (Rs)"
send $D "QUIT"; exec 5>&-

# ======================================================================
if [ $LOAD = 1 ] && [ -x bin/ors_loadtest ]; then
    section "Concurrency: 10 buyers race for 3 units"
    out=$(./bin/ors_loadtest -H "$HOST" -p "$PORT" -i "$PID" -n 10 -s 3 -a "$ADMIN" -w "$ADMIN_PW" 2>&1)
    if [ $? -eq 0 ] && grep -q "PASS (no overselling)" <<<"$out"; then
        ok "Exactly 3 orders, the other 7 refused"
    else
        bad "Load test" "$(grep -E 'Orders placed|Expected' <<<"$out" | tr '\n' ' ')"
    fi
    check_eq "$(stock_of $A "$PID")" 0 "Stock ends at exactly 0"
    check_eq "$(grep -o 'ref COD[0-9]*' <<<"$out" | sort -u | wc -l)" 3 "The 3 COD orders got 3 different payment references"
fi

# ---------------------------------------------------------------------
section "Clean-up"
expect $A ok "DELETE_PRODUCT|$PID" "Test product removed from sale"
send $C "QUIT"; send $A "QUIT"

printf '\n%s%d passed, %d failed%s\n' "$B" "$PASS" "$FAIL" "$N"
[ "$FAIL" -eq 0 ]
