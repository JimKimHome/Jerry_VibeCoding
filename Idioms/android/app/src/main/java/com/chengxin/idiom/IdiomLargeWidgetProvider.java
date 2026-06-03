package com.chengxin.idiom;

public class IdiomLargeWidgetProvider extends IdiomWidgetProvider {
    @Override
    protected int layoutRes() {
        return R.layout.idiom_widget_large;
    }

    @Override
    protected boolean showDetail() {
        return true;
    }

    @Override
    protected int requestCode() {
        return 42;
    }
}
