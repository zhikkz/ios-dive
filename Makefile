# Changed for iOS Dive. See NOTICE.
.PHONY: test linux ui extended prepare $(parts)
prepare:
	bash Tools/prepare.sh
# Each part stands alone, so they run side by side.
parts := Flight/AudioQueue Flight/Patch Flight/Ears Flight/policy Flight/Call Flight/Words Flight/Session Flight/Notices Flight/Screens Flight/receipts Flight/Faults Flight/Startup Flight/Agent Flight/Ways Flight/Ending MCP/server Route/run
test:
	@$(MAKE) --no-print-directory -j8 $(parts)
$(parts):
	@bash Tests/$@.sh
# The part of it that runs without a Mac.
linux:
	bash Tests/Linux/run.sh
ui:
	bash Tests/Flight/run.sh
extended:
	bash Tests/Flight/Assets.sh
	bash Tests/Flight/Applications.sh
	bash Tests/Flight/Gestures.sh
	bash Tests/Flight/NativeImage.sh
	bash Tests/Flight/NativeReach.sh
	bash Tests/Flight/Link.sh
