package com.chengxin.idiom;

public class IdiomSmallWidgetProvider extends IdiomWidgetProvider {
    @Override
    protected int layoutRes() {
        return R.layout.idiom_widget_small;
    }

    @Override
    protected boolean showDetail() {
        return false;
    }

    @Override
    protected int requestCode() {
        return 21;
    }
}
