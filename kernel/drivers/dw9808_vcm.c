// SPDX-License-Identifier: GPL-2.0-only
/*
 * Dongwoon DW9808 VCM support, shared across the Galaxy Tab S9 family.
 *
 * Originally copied from ubuntu-galaxy-tab-s9ultra's own dw9808_vcm.c
 * (SM-X910 Ultra) and reused for X716B's rear-camera autofocus actuator
 * (7-bit 0x0c on CCI1 bus 0; stock actuator0 is 8-bit 0x18 on cci-master 0).
 *
 * Power model. The VCM has no supply of its own: it sits on rear_cam_vio
 * (GPIO15 RCAM_LDO_EN), which the HI1337 sensor enables only while it
 * streams (and briefly at probe), and which the module EEPROM also uses.
 * The driver never enables the rail. It follows it with a regulator
 * notifier instead:
 *
 *  - Opening, probing or enumerating the sub-device never touches the
 *    hardware, so WirePlumber/libcamera enumeration and the old boot-time
 *    udev write no longer move the lens.
 *  - The first focus write while the rail is up (i.e. the sensor streams)
 *    initialises the chip with Samsung's own init table (CamX actuator
 *    driver data in com.samsung.sensormodule.0_hynix_hi1337.bin, including
 *    its 5 ms and 1 ms delays), lifts the lens off its rest stop through the
 *    same intermediate codes, enables the chip's ring (SAC) damping and
 *    slews to the target in small damped steps. Writes while the rail is
 *    down are only cached.
 *  - Before the rail goes down (REGULATOR_EVENT_PRE_DISABLE, i.e. the
 *    sensor stops streaming) and when the last file handle is closed
 *    (runtime suspend), a lens that was moved is parked with the chip's
 *    hardware soft landing, exactly as stock cam_actuator_do_soft_landing()
 *    (CONFIG_SAMSUNG_ACTUATOR_HW_SOFTLANDING) does: preset 0x0A = pos/2 - 1,
 *    timing 0x0C = 0x85, enable 0x0B = 0x01, poll status 0x05 for at most
 *    8 x 10 ms. If that fails or times out, the lens is ramped down in
 *    software instead. Then the chip is put in power-down. A lens that never
 *    moved is left alone.
 */

#include <linux/delay.h>
#include <linux/i2c.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/pm_runtime.h>
#include <linux/regulator/consumer.h>
#include <media/v4l2-ctrls.h>
#include <media/v4l2-device.h>

#define DW9808_MAX_FOCUS_POS	1023
/* Mid-plateau of the X710 contrast sweep (307-409); not measured on X716B. */
#define DW9808_DEFAULT_POS	384

#define DW9808_REG_CONTROL	0x02
#define DW9808_CONTROL_PD	BIT(0)
#define DW9808_CONTROL_RING	BIT(1)
#define DW9808_REG_POSITION_MSB	0x03
#define DW9808_REG_POSITION_LSB	0x04
#define DW9808_REG_STATUS	0x05
#define DW9808_STATUS_BUSY	GENMASK(1, 0)
#define DW9808_REG_MODE		0x06
#define DW9808_REG_VCM_FREQ	0x07
#define DW9808_REG_SL_PRESET	0x0a
#define DW9808_REG_SL_ENABLE	0x0b
#define DW9808_REG_SL_TIMING	0x0c

/* Stock busywait: 8 polls, 10 ms apart. */
#define DW9808_LANDING_POLL_US	10000
#define DW9808_LANDING_TIMEOUT_US (8 * DW9808_LANDING_POLL_US)
/* Before a position write: the previous ring-damped move must finish. */
#define DW9808_MOVE_TIMEOUT_US	10000
/* Upward slew after lift-off, ring damping enabled. */
#define DW9808_SLEW_STEP	32
/* Software fallback landing: 16 codes every 2 ms (about 50 ms from 384). */
#define DW9808_LAND_STEP	16
#define DW9808_LAND_DELAY_US	2000

struct dw9808_device {
	struct v4l2_ctrl_handler controls;
	struct v4l2_subdev subdev;
	struct regulator *vcc;
	struct notifier_block rail_nb;
	/* Protects the fields below and all register access. */
	struct mutex lock;
	u16 position;		/* last requested position (control value) */
	u16 hw_position;	/* last position written to the chip */
	bool rail_up;		/* rear_cam_vio is enabled (by its other users) */
	bool active;		/* chip initialised and lens possibly lifted */
};

static inline struct dw9808_device *to_dw9808(struct v4l2_subdev *subdev)
{
	return container_of(subdev, struct dw9808_device, subdev);
}

static struct i2c_client *dw9808_client(struct dw9808_device *dw9808)
{
	return v4l2_get_subdevdata(&dw9808->subdev);
}

static int dw9808_write(struct i2c_client *client, u8 reg, u8 value)
{
	int ret = i2c_smbus_write_byte_data(client, reg, value);

	if (ret < 0)
		dev_err(&client->dev, "register 0x%02x write failed: %d\n",
			reg, ret);
	return ret;
}

static int dw9808_write_position(struct i2c_client *client, u16 position)
{
	u8 data[] = {
		DW9808_REG_POSITION_MSB,
		(position >> 8) & 0x03,
		position & 0xff,
	};
	int ret = i2c_master_send(client, data, sizeof(data));

	if (ret < 0)
		return ret;
	return ret == sizeof(data) ? 0 : -EIO;
}

static int dw9808_wait_idle(struct i2c_client *client, unsigned int poll_us,
			    unsigned int timeout_us)
{
	unsigned int waited = 0;
	int status;

	for (;;) {
		status = i2c_smbus_read_byte_data(client, DW9808_REG_STATUS);
		if (status < 0)
			return status;
		if (!(status & DW9808_STATUS_BUSY))
			return 0;
		if (waited >= timeout_us)
			return -ETIMEDOUT;
		usleep_range(poll_us, poll_us + poll_us / 10);
		waited += poll_us;
	}
}

static int dw9808_move(struct dw9808_device *dw9808, u16 position)
{
	struct i2c_client *client = dw9808_client(dw9808);
	int ret;

	ret = dw9808_wait_idle(client, 1000, DW9808_MOVE_TIMEOUT_US);
	if (ret == -ETIMEDOUT)
		dev_dbg(&client->dev, "previous move still busy, writing anyway\n");
	else if (ret)
		return ret;

	ret = dw9808_write_position(client, position);
	if (!ret)
		dw9808->hw_position = position;
	return ret;
}

static void dw9808_power_down(struct dw9808_device *dw9808);

/*
 * Initialise the chip and bring the lens from rest to @target. Caller holds
 * the lock and has checked that the rail is up.
 */
static int dw9808_power_up(struct dw9808_device *dw9808, u16 target)
{
	/* Samsung's CamX init table, with its delays. */
	static const struct {
		u8 reg;
		u8 value;
		unsigned int delay_us;
	} init[] = {
		{ DW9808_REG_CONTROL, DW9808_CONTROL_PD, 0 },
		{ DW9808_REG_CONTROL, 0x00, 5000 },
		{ DW9808_REG_MODE, 0x60, 0 },		/* SAC mode */
		{ DW9808_REG_VCM_FREQ, 0x05, 0 },	/* SAC timing */
	};
	/* Stock lift-off codes, each held 1 ms, written before ring mode. */
	static const u16 lift_off[] = { 175, 250, 280, 299 };
	struct i2c_client *client = dw9808_client(dw9808);
	unsigned int i;
	u16 position;
	int ret;

	dw9808->hw_position = 0;
	for (i = 0; i < ARRAY_SIZE(init); i++) {
		ret = dw9808_write(client, init[i].reg, init[i].value);
		if (ret)
			goto power_down;
		if (init[i].delay_us)
			usleep_range(init[i].delay_us, init[i].delay_us + 100);
	}
	/* From here on the lens may leave its stop: land it on failure. */
	dw9808->active = true;

	for (i = 0; i < ARRAY_SIZE(lift_off); i++) {
		position = min(lift_off[i], target);
		ret = dw9808_write_position(client, position);
		if (ret)
			goto land;
		dw9808->hw_position = position;
		usleep_range(1000, 1100);
		if (position == target)
			break;
	}

	ret = dw9808_write(client, DW9808_REG_CONTROL, DW9808_CONTROL_RING);
	if (ret)
		goto land;

	while (dw9808->hw_position < target) {
		position = min_t(u16, dw9808->hw_position + DW9808_SLEW_STEP,
				 target);
		ret = dw9808_move(dw9808, position);
		if (ret)
			goto land;
		usleep_range(1000, 1100);
	}
	return 0;

land:
	dev_err(&client->dev, "lens power-up failed: %d\n", ret);
	/* Park what was lifted; the next focus write retries from scratch. */
	dw9808_power_down(dw9808);
	return ret;
power_down:
	dw9808_write(client, DW9808_REG_CONTROL, DW9808_CONTROL_PD);
	return ret;
}

static int dw9808_read_position(struct i2c_client *client)
{
	int msb, lsb;

	msb = i2c_smbus_read_byte_data(client, DW9808_REG_POSITION_MSB);
	if (msb < 0)
		return msb;
	lsb = i2c_smbus_read_byte_data(client, DW9808_REG_POSITION_LSB);
	if (lsb < 0)
		return lsb;
	return ((msb & 0x03) << 8) | lsb;
}

/* Stock cam_actuator_do_soft_landing(), with errors propagated. */
static int dw9808_hw_soft_landing(struct dw9808_device *dw9808)
{
	struct i2c_client *client = dw9808_client(dw9808);
	int control, position, ret;

	ret = dw9808_wait_idle(client, DW9808_LANDING_POLL_US,
			       DW9808_LANDING_TIMEOUT_US);
	if (ret)
		return ret;

	control = i2c_smbus_read_byte_data(client, DW9808_REG_CONTROL);
	if (control < 0)
		return control;
	if (control & DW9808_CONTROL_PD)
		return 0;	/* already powered down: nothing to park */

	position = dw9808_read_position(client);
	if (position < 0)
		return position;
	dw9808->hw_position = position;
	if (position < 2)
		return 0;	/* at rest; the preset would underflow */

	/* The preset register holds pos/2: start from at most mid-range. */
	if (position > 512) {
		ret = dw9808_write_position(client, 511);
		if (ret)
			return ret;
		dw9808->hw_position = 511;
		ret = dw9808_wait_idle(client, DW9808_LANDING_POLL_US,
				       DW9808_LANDING_TIMEOUT_US);
		if (ret)
			return ret;
		position = 512;
	}

	ret = dw9808_write(client, DW9808_REG_SL_PRESET, (position >> 1) - 1);
	if (!ret)
		ret = dw9808_write(client, DW9808_REG_SL_TIMING, 0x85);
	if (!ret)
		ret = dw9808_write(client, DW9808_REG_SL_ENABLE, 0x01);
	if (ret)
		return ret;

	ret = dw9808_wait_idle(client, DW9808_LANDING_POLL_US,
			       DW9808_LANDING_TIMEOUT_US);
	if (!ret)
		dw9808->hw_position = 0;
	return ret;
}

/* Fallback: walk the lens down in small steps from the last known code. */
static void dw9808_sw_landing(struct dw9808_device *dw9808)
{
	struct i2c_client *client = dw9808_client(dw9808);
	int position = dw9808->hw_position;

	while (position > 0) {
		position = max(position - DW9808_LAND_STEP, 0);
		if (dw9808_write_position(client, position))
			return;
		dw9808->hw_position = position;
		usleep_range(DW9808_LAND_DELAY_US, DW9808_LAND_DELAY_US + 200);
	}
}

/* Park a lifted lens and power the chip down. Caller holds the lock. */
static void dw9808_power_down(struct dw9808_device *dw9808)
{
	struct i2c_client *client = dw9808_client(dw9808);
	int ret;

	if (!dw9808->active)
		return;

	ret = dw9808_hw_soft_landing(dw9808);
	if (ret) {
		dev_warn(&client->dev,
			 "hardware soft landing failed (%d), ramping down\n",
			 ret);
		dw9808_sw_landing(dw9808);
	}
	dw9808_write(client, DW9808_REG_CONTROL, DW9808_CONTROL_PD);
	dw9808->active = false;
}

static int dw9808_rail_event(struct notifier_block *nb, unsigned long event,
			     void *data)
{
	struct dw9808_device *dw9808 =
		container_of(nb, struct dw9808_device, rail_nb);

	/*
	 * Called from regulator_enable()/regulator_disable() of the rail's
	 * other users with the regulator locked: never call regulator APIs
	 * on vcc here, and never with dw9808->lock held elsewhere.
	 */
	mutex_lock(&dw9808->lock);
	if (event & REGULATOR_EVENT_PRE_DISABLE) {
		dw9808_power_down(dw9808);
		dw9808->rail_up = false;
	}
	if (event & (REGULATOR_EVENT_ENABLE | REGULATOR_EVENT_ABORT_DISABLE))
		dw9808->rail_up = true;
	if (event & REGULATOR_EVENT_DISABLE)
		dw9808->rail_up = false;
	mutex_unlock(&dw9808->lock);

	return NOTIFY_OK;
}

static int dw9808_set_control(struct v4l2_ctrl *control)
{
	struct dw9808_device *dw9808 = container_of(control->handler,
						    struct dw9808_device,
						    controls);
	struct i2c_client *client = dw9808_client(dw9808);
	int ret;

	if (control->id != V4L2_CID_FOCUS_ABSOLUTE)
		return -EINVAL;

	/* The control handler shares dw9808->lock, which is held here. */
	dw9808->position = control->val;

	/* Not opened: only cache. Lens movement needs an open file handle. */
	ret = pm_runtime_get_if_in_use(&client->dev);
	if (ret <= 0)
		return ret < 0 ? ret : 0;

	if (!dw9808->rail_up)
		ret = 0;	/* sensor not streaming: applied on a later write */
	else if (!dw9808->active)
		ret = dw9808_power_up(dw9808, dw9808->position);
	else
		ret = dw9808_move(dw9808, dw9808->position);

	pm_runtime_put(&client->dev);
	return ret;
}

static const struct v4l2_ctrl_ops dw9808_control_ops = {
	.s_ctrl = dw9808_set_control,
};

static int dw9808_open(struct v4l2_subdev *subdev,
			struct v4l2_subdev_fh *fh)
{
	/* Bookkeeping only: resume does not touch the hardware. */
	return pm_runtime_resume_and_get(subdev->dev);
}

static int dw9808_close(struct v4l2_subdev *subdev,
			 struct v4l2_subdev_fh *fh)
{
	pm_runtime_put(subdev->dev);
	return 0;
}

static const struct v4l2_subdev_internal_ops dw9808_internal_ops = {
	.open = dw9808_open,
	.close = dw9808_close,
};

static const struct v4l2_subdev_ops dw9808_subdev_ops = {};

static int dw9808_suspend(struct device *dev)
{
	struct i2c_client *client = to_i2c_client(dev);
	struct v4l2_subdev *subdev = i2c_get_clientdata(client);
	struct dw9808_device *dw9808 = to_dw9808(subdev);

	mutex_lock(&dw9808->lock);
	dw9808_power_down(dw9808);
	mutex_unlock(&dw9808->lock);
	return 0;
}

static int dw9808_resume(struct device *dev)
{
	/* Nothing to do: the lens moves only on a focus write. */
	return 0;
}

static DEFINE_RUNTIME_DEV_PM_OPS(dw9808_pm_ops, dw9808_suspend,
				 dw9808_resume, NULL);

static int dw9808_probe(struct i2c_client *client)
{
	struct dw9808_device *dw9808;
	struct v4l2_ctrl *focus;
	int ret;

	dw9808 = devm_kzalloc(&client->dev, sizeof(*dw9808), GFP_KERNEL);
	if (!dw9808)
		return -ENOMEM;

	ret = devm_mutex_init(&client->dev, &dw9808->lock);
	if (ret)
		return ret;

	dw9808->vcc = devm_regulator_get(&client->dev, "vcc");
	if (IS_ERR(dw9808->vcc))
		return dev_err_probe(&client->dev, PTR_ERR(dw9808->vcc),
				     "failed to get VCC supply\n");

	v4l2_i2c_subdev_init(&dw9808->subdev, client, &dw9808_subdev_ops);
	dw9808->subdev.flags |= V4L2_SUBDEV_FL_HAS_DEVNODE;
	dw9808->subdev.internal_ops = &dw9808_internal_ops;
	dw9808->subdev.entity.function = MEDIA_ENT_F_LENS;

	v4l2_ctrl_handler_init(&dw9808->controls, 1);
	dw9808->controls.lock = &dw9808->lock;
	focus = v4l2_ctrl_new_std(&dw9808->controls, &dw9808_control_ops,
				  V4L2_CID_FOCUS_ABSOLUTE, 0,
				  DW9808_MAX_FOCUS_POS, 1, DW9808_DEFAULT_POS);
	/*
	 * Re-writing the cached value must still move the lens: a write made
	 * while the sensor was idle is only applied by a later write.
	 */
	if (focus)
		focus->flags |= V4L2_CTRL_FLAG_EXECUTE_ON_WRITE;
	dw9808->subdev.ctrl_handler = &dw9808->controls;
	if (dw9808->controls.error) {
		ret = dw9808->controls.error;
		goto free_controls;
	}
	dw9808->position = DW9808_DEFAULT_POS;

	/*
	 * Track the shared rail. Sample it first, then register: an enable in
	 * between is reported by the notifier as well.
	 */
	dw9808->rail_up = regulator_is_enabled(dw9808->vcc) > 0;
	dw9808->rail_nb.notifier_call = dw9808_rail_event;
	ret = devm_regulator_register_notifier(dw9808->vcc, &dw9808->rail_nb);
	if (ret) {
		dev_err_probe(&client->dev, ret,
			      "failed to watch the VCC supply\n");
		goto free_controls;
	}

	ret = media_entity_pads_init(&dw9808->subdev.entity, 0, NULL);
	if (ret)
		goto free_controls;

	pm_runtime_set_suspended(&client->dev);
	pm_runtime_enable(&client->dev);

	ret = v4l2_async_register_subdev(&dw9808->subdev);
	if (ret)
		goto disable_pm;

	return 0;

disable_pm:
	pm_runtime_disable(&client->dev);
	media_entity_cleanup(&dw9808->subdev.entity);
free_controls:
	v4l2_ctrl_handler_free(&dw9808->controls);
	return ret;
}

static void dw9808_remove(struct i2c_client *client)
{
	struct v4l2_subdev *subdev = i2c_get_clientdata(client);
	struct dw9808_device *dw9808 = to_dw9808(subdev);

	v4l2_async_unregister_subdev(subdev);
	pm_runtime_disable(&client->dev);
	mutex_lock(&dw9808->lock);
	dw9808_power_down(dw9808);
	mutex_unlock(&dw9808->lock);
	pm_runtime_set_suspended(&client->dev);
	v4l2_ctrl_handler_free(&dw9808->controls);
	media_entity_cleanup(&subdev->entity);
}

static const struct of_device_id dw9808_of_match[] = {
	{ .compatible = "dongwoon,dw9808-vcm" },
	{}
};
MODULE_DEVICE_TABLE(of, dw9808_of_match);

static struct i2c_driver dw9808_driver = {
	.driver = {
		.name = "dw9808-vcm",
		.of_match_table = dw9808_of_match,
		.pm = pm_ptr(&dw9808_pm_ops),
	},
	.probe = dw9808_probe,
	.remove = dw9808_remove,
};
module_i2c_driver(dw9808_driver);

MODULE_DESCRIPTION("Dongwoon DW9808 VCM driver");
MODULE_LICENSE("GPL");
