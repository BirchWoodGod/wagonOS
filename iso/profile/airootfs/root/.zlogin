# Start the WagonOS installer on the first console
if [[ "$(tty)" == /dev/tty1 && -z "${WAGON_INSTALL_RAN:-}" ]]; then
	export WAGON_INSTALL_RAN=1
	wagon-install
fi
