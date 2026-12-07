#!/bin/env bash

if [[ $BASH_SOURCE = */* ]]; then
  cd -- "${BASH_SOURCE%/*}/" || exit
fi

softdevice=s140
softdevice_version=7.2.0
softdevice_id=0x0100


# TODO: find a way to manage this automatically, I don't want to rely on action build #.
application_version=1
bootloader_version=1

# Keep the application, bootloader, DFU metadata, and output names on Ultra.
export CURRENT_DEVICE_TYPE=ultra
device_type=$CURRENT_DEVICE_TYPE
hw_version=0

echo "Building firmware for $device_type (hw_version=$hw_version)"

set -e

# Signing is optional and uses a key supplied outside the source tree.
if [[ -n $DFU_SIGNING_KEY ]]; then
  if [[ $DFU_SIGNING_KEY != /* || ! -f $DFU_SIGNING_KEY || ! -r $DFU_SIGNING_KEY ]]; then
    echo "DFU_SIGNING_KEY must name a readable file by absolute path." >&2
    exit 1
  fi
fi

if [[ -d objects ]]; then
  find objects -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
else
  mkdir -p objects
fi

(
  cd bootloader
  make -j
)

(
  cd application
  make -j
)

if [[ -z $DFU_SIGNING_KEY ]]; then
  echo "Source build complete. Firmware images are in firmware/objects."
  exit 0
fi

(
  cd objects

  cp ../nrf52_sdk/components/softdevice/${softdevice}/hex/${softdevice}_nrf52_${softdevice_version}_softdevice.hex softdevice.hex
  
  nrfutil nrf5sdk-tools pkg generate \
    --hw-version $hw_version \
    --bootloader  bootloader.hex   --bootloader-version  $bootloader_version  --key-file "$DFU_SIGNING_KEY" \
    --application application.hex  --application-version $application_version\
    --softdevice  softdevice.hex \
    --sd-req ${softdevice_id} --sd-id ${softdevice_id} \
    ${device_type}-dfu-full.zip
	
  nrfutil nrf5sdk-tools pkg generate \
    --hw-version $hw_version --key-file "$DFU_SIGNING_KEY" \
    --application application.hex  --application-version $application_version \
    --sd-req ${softdevice_id} \
    ${device_type}-dfu-app.zip

  nrfutil nrf5sdk-tools settings generate \
    --family NRF52840 \
    --application application.hex --application-version $application_version \
    --softdevice softdevice.hex \
    --bootloader-version $bootloader_version --bl-settings-version 2 \
    settings.hex
  mergehex \
    --merge \
    settings.hex \
    application.hex \
    --output application_merged.hex

  mergehex \
    --merge \
      bootloader.hex \
      application_merged.hex \
      softdevice.hex \
    --output fullimage.hex

  tmp_dir=$(mktemp -d ./binaries.XXXXXXXX)
  cp *.hex "$tmp_dir"
  mv $tmp_dir/application_merged.hex $tmp_dir/application.hex
  rm $tmp_dir/settings.hex
  zip -j ${device_type}-binaries.zip $tmp_dir/*.hex
  rm -rf $tmp_dir
)
