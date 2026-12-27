package com.godot.game;

import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Log;
import android.view.SurfaceHolder;
import android.view.View;

import androidx.annotation.NonNull;

import org.godotengine.godot.Godot;
import org.godotengine.godot.GodotRenderView;
import org.godotengine.godot.gl.GLSurfaceView;

import java.lang.ref.WeakReference;

/**
 * Калитка между экраном телефона и потоком рисования (ADR-040, § 8).
 *
 * Свернули игру — Android забирает поверхность, на которой она рисует; вернулись — даёт новую. Бывает, что один
 * кадр длиннее всей отлучки: строится мир, пишется сохранение, телефон слабый. Поток рисования тогда пропажи не
 * видел: дорисовал в никуда, счёл поверхность негодной и ждёт, когда её заберут. А её уже забрали и вернули —
 * экран чёрный, пока игру не свернут ещё раз.
 *
 * До Godot 4.3 окно само дожидалось потока; ожидание убрали, чтобы окно не зависало (godotengine/godot#93933).
 * Калитка ждёт, не останавливая окна: о новой поверхности поток узнаёт, только когда отпустил прежнюю.
 */
final class SurfaceGate implements SurfaceHolder.Callback2 {
	private static final String TAG = "MurGlitch";
	/** Экран, у которого калитка уже стоит: окно бывает новым, а экран игры — прежним. */
	private static WeakReference<View> guarded = new WeakReference<>(null);

	private final GLSurfaceView view;
	private final Handler window = new Handler(Looper.getMainLooper());
	/** Поток отпустил прежнюю поверхность. До самой первой отпускать нечего. */
	private boolean released = true;
	/** Новая поверхность уже есть, а поток о ней ещё не знает. */
	private boolean waiting;
	private long waitingSince;
	/** Номер последнего вопроса потоку: ответы на прежние не в счёт. */
	private int question;

	private SurfaceGate(GLSurfaceView view) {
		this.view = view;
	}

	/** Поставить калитку. Зовёт GodotApp.onCreate — поверхности у экрана ещё нет. */
	static void install(Godot godot) {
		GodotRenderView render = godot == null ? null : godot.getRenderView();
		if (render == null || !(render.getView() instanceof GLSurfaceView)) {
			return; // Vulkan рисует через другой экран.
		}
		GLSurfaceView view = (GLSurfaceView) render.getView();
		if (guarded.get() == view) {
			return;
		}
		guarded = new WeakReference<>(view);
		SurfaceHolder holder = view.getHolder();
		holder.removeCallback(view);
		holder.addCallback(new SurfaceGate(view));
		Log.i(TAG, "SurfaceGate: стоит");
	}

	@Override
	public void surfaceDestroyed(@NonNull SurfaceHolder holder) {
		view.surfaceDestroyed(holder);
		released = false;
		waiting = false;
		ask(holder);
	}

	@Override
	public void surfaceCreated(@NonNull SurfaceHolder holder) {
		if (released) {
			view.surfaceCreated(holder);
			return;
		}
		waiting = true;
		waitingSince = SystemClock.uptimeMillis();
		ask(holder); // Ещё раз: окно могли создать заново, а с ним и поток.
	}

	/** Размер поток запомнит и без поверхности. */
	@Override
	public void surfaceChanged(@NonNull SurfaceHolder holder, int format, int width, int height) {
		view.surfaceChanged(holder, format, width, height);
	}

	@Override
	public void surfaceRedrawNeededAsync(@NonNull SurfaceHolder holder, @NonNull Runnable drawingFinished) {
		view.surfaceRedrawNeededAsync(holder, drawingFinished);
	}

	/** Android зовёт surfaceRedrawNeededAsync, а этот вызов экран Godot и сам пропускает. */
	@Override
	public void surfaceRedrawNeeded(@NonNull SurfaceHolder holder) {
	}

	/**
	 * Спросить поток, отпустил ли он поверхность. Просьбу «нарисуй и скажи» он, закончив кадр, выполняет сразу —
	 * рисовать не на чем, — но прежде отпускает поверхность, которой не стало.
	 */
	private void ask(SurfaceHolder holder) {
		int asked = ++question;
		view.surfaceRedrawNeededAsync(holder, () -> window.post(() -> answered(holder, asked)));
	}

	private void answered(SurfaceHolder holder, int asked) {
		if (asked != question) {
			return;
		}
		released = true;
		if (waiting) {
			waiting = false;
			long late = SystemClock.uptimeMillis() - waitingSince;
			Log.w(TAG, "SurfaceGate: поверхность отдана через " + late + " мс, раньше поток дорисовывал старый кадр");
			view.surfaceCreated(holder);
		}
	}
}
